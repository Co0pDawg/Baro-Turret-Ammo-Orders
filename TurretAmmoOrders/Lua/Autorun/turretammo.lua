-- Turret Ammo Orders: bots swap a single-slot turret loader's ammo box to the prefab identifier
-- stored on the turret item as tag "ammowant:<identifier>" (Rule R1). On a multi-slot railgun loader the choice is
-- swapped in as the next shot (reordered in place when present, or fetched at once when absent), and Load Items
-- helpers load only the chosen ammo while an acceptable unreserved spare exists.
-- Thin game glue; pure decisions live in Lua/TurretAmmoOrders/logic.lua.
-- Re-running this file (cl_reloadlua in single player, reloadlua on a server) replaces the patch,
-- hooks and console command by identifier and starts with fresh state.

-- Behaviour 1: run in single player and on a server; register nothing on a multiplayer client.
if CLIENT and Game ~= nil and Game.IsMultiplayer then
    return
end

local ok_logic, logic = pcall(require, "TurretAmmoOrders.logic")
if not ok_logic or type(logic) ~= "table" then
    print("[TurretAmmoOrders] could not load TurretAmmoOrders.logic, mod is off: " .. tostring(logic))
    return
end

local ok_scan, scan = pcall(require, "TurretAmmoOrders.scan")
if not ok_scan or type(scan) ~= "table" then
    print("[TurretAmmoOrders] could not load TurretAmmoOrders.scan, mod is off: " .. tostring(scan))
    return
end

local VERSION = "0.6.0"
local GUNNER_SCAN_MAX_AGE = 2.0
-- S3: a loader the mod acts on (single-slot or multi-slot railgun) is checked the moment it runs dry, which may be
-- long after its last scan. The published count of the boxes aboard is then good for this long; a new one is asked for
-- once it is WATCHED_POOL_REFRESH_AGE old. Every box found in it is checked again on the item itself before a bot is
-- sent.
local WATCHED_POOL_MAX_AGE = 120.0
local WATCHED_POOL_REFRESH_AGE = 15.0
local GUNNER_CHECK_INTERVAL = 0.25
local CALLOUT_KEY = "turretammo.outofammo"
local CALLOUT_FALLBACK = "That was our last [old]. Switching to [new]."
local CALLOUT_SPEECH_ID = "turretammooutofammo"
local CALLOUT_MIN_DURATION = 5
local ORDER_KEY = "turretammo.ordersupdated"
local ORDER_FALLBACK = "Ammo orders updated!"
local ORDER_SPEECH_ID = "turretammoordersupdated"
local CORE_SCAN_FALLBACK_SECONDS = 30.0
local SLOW_CALL_THRESHOLD = 0.015
local PREFIX = "[TurretAmmoOrders] "
local TURRET_CLASS = "Barotrauma.Items.Components.Turret"
local MOVE_ITEM_CLASS = "Barotrauma.AIObjectiveMoveItem"
local OPERATE_ITEM_CLASS = "Barotrauma.AIObjectiveOperateItem"
local OBJECTIVE_LIST_CLASS = "System.Collections.Generic.List`1[[Barotrauma.AIObjective, "
    .. (CLIENT and "Barotrauma" or "DedicatedServer") .. "]]"
local OBJECTIVE_MANAGER_CLASS = "Barotrauma.AIObjectiveManager"
local CREW_AI_OPERATE_TYPES = { "System.Single", "Barotrauma.Character", "Barotrauma.AIObjectiveOperateItem" }
local TURRET_AMMO_SOURCE_TAG = "turretammosource"
local DEPTH_CHARGE_AMMO_SOURCE_TAG = "depthchargeammosource"
-- S1: every railgun loader carries it (modern six-slot, legacy five-slot and the legacy single ones); no other
-- vanilla loader has more than one slot.
local RAILGUN_AMMO_SOURCE_TAG = "railgunammosource"
-- Standalone AIObjectiveMoveItem added to ObjectiveManager.Objectives does not override GetPriority
-- (AIObjective.cs:405 uses BasePriority + CumulatedDevotion). A fresh order gets ManualPriority =
-- HighestManualOrderPriority -> priority 69 (AIObjectiveManager.cs:895), and CurrentOrder wins only
-- when strictly higher than the top objective (AIObjectiveManager.cs:257). 75 sits in 71-89: above
-- fresh orders (69) and below EmergencyObjectivePriority (90).
local SEND_BASE_PRIORITY = 75
local USAGE = "turretammo list | set <index> <identifier> | clear <index|all> | mode <index> <fill|one>"
    .. " | send <bot name> <turret index> | status"

local state = logic.new_state()
local event_seq = 0
local panel_scan = scan.new_state()
local error_times = {}
local slow_times = {}
local patch_status = {}
local registration_failed = false
local disabled_for_round = false
local mod_clock = 0
local last_wall_time = nil
local last_poll_time = -1
local move_item_ctor = nil
local callout_memory = {}
local callout_checks = {}
-- O3: turret id -> { before, after } wanted ammo (false = none) of the panel clicks not announced yet.
local order_changes = {}
-- N5: released swaps whose move is abandoned once the bot has changed over to its new order.
local late_releases = {}
-- Turret id -> { at, objective, watch } of the last full gunner check. watch (S2) is the ItemContainer of an acted-on
-- loader that held usable ammo at that check; the gun is checked again the moment its count reaches 0, then watch is
-- cleared until a later check finds usable ammo again.
local gunner_checks = {}
local gunner_scan_requested = false
local core_scan_failed_at = nil
local panel_stepping = false
-- H7: the frame (game clock, which stands still within one) of the last scan step by the core and by the panel, so
-- the two never both step in one frame. LuaCs runs think hooks in no fixed order, so each side checks the other.
local core_step_frame = nil
local core_step_result = nil
local panel_step_frame = nil
local step_core_scan
-- Per-loader failure wait timestamps, known main-sub refill turrets with a pick, and think reorder state.
local reorder = {
    RETRY_WAIT = 5.0,
    THINK_INTERVAL = 1.0,
    waits = {},
    read_waits = {},
    known_turrets = {},
    last_think_time = -1,
    deferred = false,
    scanned_sub = nil, -- the main submarine the first scan was asked for
}
-- Re-entrancy guard and per-objective / per-loader caches for AIObjectiveLoadItem.IsValidContainable.
local load_item = {
    CLASS = "Barotrauma.AIObjectiveLoadItem",
    TYPES = { "Barotrauma.Item" },
    PATCH_ID = "turretammo.loaditem.isvalidcontainable.after",
    CACHE_TTL = 1.0,
    CACHE_MAX = 64,
    SEARCH_MAX = 32,
    LOWEST_PCT_TOLERANCE = 0.01,
    MAX_DISTANCE = 10000, -- the game's search never picks a box this far away
    MAX_RESTARTS = 3, -- times one objective's search is started over
    HELD_BACK_SECONDS = 30.0,
    held_back = {},
    held_back_count = 0,
    reentrant = false,
    cache = {},
    cache_count = 0,
    search_cache = {},
    search_count = 0,
}
-- Railgun Fill mode state and helpers (top-up drops, store trips, target watch, Send fill jobs).
local fill = {
    NO_TARGET_WAIT = 1.5,
    CHECK_GAP_RESET = 1.0,
    SCAN_WAIT_TIMEOUT = 10.0,
    FOREIGN_WAIT_TIMEOUT = 30.0,
    PREEMPT_SPARE_INTERVAL = 1.0,
    LEFTOVER_INTERVAL = 1.0,
    LEFTOVER_IDLE_WAIT = 3.0,
    STORE_RETRY_WAIT = 30.0,
    STORE_RETRY_WAIT_MAX = 240.0,
    MAX_STORE_FAILURES = 2,
    MAX_SEND_FAILURES = 2,
    MAX_LEFTOVER_FAILS = 3,
    RACK_TAG = "railgunammocontainer",
    RACK_TAG_ARG = "railgunammocontainer",
    target_field_ok = false,
    target_watch = {},
    store_queue = {},
    put_away = {}, -- per turret: failed rounds, shared wait and failed racks of its queued shells
    active_store = {},
    send_jobs = {},
    last_leftover_time = -1,
    leftover_idle_since = {},
}
if Identifier ~= nil then
    local ok_rack_id, rack_id = pcall(Identifier, fill.RACK_TAG)
    if ok_rack_id and rack_id ~= nil then
        fill.RACK_TAG_ARG = rack_id
    end
end

function load_item.clear_cache()
    load_item.cache = {}
    load_item.cache_count = 0
    -- A pick or a reserved box changed, so what a running search held back may be wanted now.
    for _, held in pairs(load_item.held_back) do
        held.is_lost = held.answer ~= nil
    end
end

local function log_line(message)
    print(PREFIX .. tostring(message))
end

local function is_paused()
    return CLIENT == true and Game ~= nil and Game.Paused == true
end

local function update_clock()
    if Timer == nil or Timer.GetTime == nil then
        return mod_clock
    end
    local ok, wall = pcall(Timer.GetTime)
    if not ok or type(wall) ~= "number" then
        return mod_clock
    end
    if last_wall_time == nil then
        last_wall_time = wall
        return mod_clock
    end
    local delta = wall - last_wall_time
    last_wall_time = wall
    if not is_paused() and delta > 0 then
        mod_clock = mod_clock + delta
    end
    return mod_clock
end

local function now()
    return update_clock()
end

local function log_event(t, kind, message)
    log_line(message)
    event_seq = event_seq + 1
    logic.record_event(state, t, kind, message)
end

-- Named readers, so a call allocates no closure (the gun's hook reads these flags while a refill swap is pending).
local function read_abandon_flag(obj)
    return obj.Abandon
end

local function read_completed_flag(obj)
    return obj.IsCompleted
end

local function read_objective_flags(obj)
    if obj == nil then
        return false, false
    end
    local completed = false
    local abandoned = false
    local ok_a, a = pcall(read_abandon_flag, obj)
    if ok_a and a == true then
        abandoned = true
    end
    if not abandoned then
        local ok_c, c = pcall(read_completed_flag, obj)
        if ok_c and c == true then
            completed = true
        end
    end
    return completed, abandoned
end

local is_parent_replaced -- set below, next to is_parent_current

-- Has a player taken this character over? IsPlayer covers the character controlled here and, on a server, by a client.
function fill.is_player_controlled(character)
    if character == nil then
        return false
    end
    local is_player = character.IsPlayer
    if type(is_player) == "boolean" then
        return is_player
    end
    return character.IsBot == false
end

-- An abandoned move makes its character drop the item it carries (AIObjectiveMoveItem.OnAbandon). A player keeps it.
function fill.keep_item_if_player(entry)
    if entry.objective ~= nil and fill.is_player_controlled(entry.bot) then
        pcall(function() entry.objective.DropIfFails = false end)
    end
end

function fill.abandon_move(entry)
    fill.keep_item_if_player(entry)
    pcall(function() entry.objective.Abandon = true end)
end

-- Takes a swap out of the pending table. A swap into an acted-on loader that ends somewhere other than the gun's own
-- check (a poll of the think hook, the panel or a console command settled or released it) leaves the loader unwatched
-- until the gun's next scheduled check, which can be 0.25 s away: the box or shell that was put in may run empty by
-- then, and the game reloads in the frame the loader runs dry. So the gun is looked at in its next call
-- (is_gunner_check_due). Before its first call there is no check record and the first call is a check anyway.
local function clear_pending(turret_id, entry)
    logic.clear_pending_swap(state, turret_id)
    load_item.clear_cache()
    if entry ~= nil then
        local last = gunner_checks[turret_id]
        if last ~= nil then
            last.recheck = true
        end
    end
end

local function release_pending_swap(turret_id, t, reason, apply_backoff, exclude_box)
    local entry = state.pending[turret_id]
    if entry == nil then
        return nil
    end
    local obj_completed, obj_abandoned = read_objective_flags(entry.objective)
    if entry.objective ~= nil and not obj_completed and not obj_abandoned then
        if is_parent_replaced(entry.parent_objective) then
            late_releases[#late_releases + 1] = entry
        else
            fill.abandon_move(entry)
        end
    end
    clear_pending(turret_id, entry)
    logic.invalidate_cache(state, turret_id)
    if exclude_box == true and entry.box_id ~= nil then
        logic.exclude_box(state, turret_id, entry.box_id, t, logic.BOX_EXCLUSION_SECONDS)
    end
    log_event(t, "abandoned", string.format(
        "swap abandoned (%s): %s (#%s) wanted %s (bot %s)",
        tostring(reason), tostring(entry.turret_name), tostring(turret_id),
        tostring(entry.wanted), tostring(entry.bot_name)
    ))
    if apply_backoff == true then
        logic.set_backoff(state, turret_id, t, logic.BACKOFF_SECONDS)
        log_event(t, "backoff", string.format(
            "back-off: %s (#%s) paused for %d s",
            tostring(entry.turret_name), tostring(turret_id), logic.BACKOFF_SECONDS
        ))
    end
    return entry
end

local function release_all_pending(t, reason)
    local ids = {}
    local count = 0
    for turret_id in pairs(state.pending) do
        count = count + 1
        ids[count] = turret_id
    end
    for i = 1, count do
        release_pending_swap(ids[i], t, reason, false, false)
    end
end

local function report_error(hook_name, err, disable_round)
    local t = now()
    local newly_disabled = disable_round and not disabled_for_round
    if disable_round then
        disabled_for_round = true
    end
    if logic.is_report_due(error_times, hook_name, t, logic.ERROR_INTERVAL) then
        local suffix = disable_round and "; disabled for this round" or ""
        log_event(t, "error", "error in " .. hook_name .. ": " .. tostring(err) .. suffix)
    end
    if newly_disabled then
        fill.end_all_send_jobs(t, "disabled")
        fill.release_all_stores(true)
        fill.store_queue = {}
        fill.put_away = {}
        fill.leftover_idle_since = {}
        release_all_pending(t, "disabled")
    end
end

-- Wrap a patch or hook body so a Lua error never breaks vanilla behaviour.
-- Returns a value only when the body returned one: any returned value, even nil, replaces a patched result.
local function guarded(hook_name, body, disable_on_error)
    return function(a, b)
        local ok, result = pcall(body, a, b)
        if not ok then
            report_error(hook_name, result, disable_on_error)
            return
        end
        if result ~= nil then
            return result
        end
    end
end

local function is_ai_side()
    return not (CLIENT and Game ~= nil and Game.IsMultiplayer)
end

-- Safe collection conversion: uses ipairs on Lua tables and generic `for v in col` on C# IEnumerable.
-- Never uses pairs on C# collections.
local function to_list_checked(collection)
    local out = {}
    local count = 0
    if collection == nil then
        return out, true
    end
    if type(collection) == "table" then
        for _, value in ipairs(collection) do
            count = count + 1
            out[count] = value
        end
        return out, true
    end
    -- Deliberate bare `for ... in` for C# collections (LuaCs: pairs does not iterate them).
    local ok = pcall(function()
        for value in collection do
            if value ~= nil then
                count = count + 1
                out[count] = value
            end
        end
    end)
    return out, ok
end

local function to_list(collection)
    local list = to_list_checked(collection)
    return list
end

local function is_collection_empty(collection)
    if collection == nil then
        return true
    end
    if type(collection) == "table" then
        return next(collection) == nil
    end
    -- Deliberate bare `for ... in` for C# collections (LuaCs: pairs does not iterate them).
    local ok, empty = pcall(function()
        for item in collection do
            if item ~= nil then
                return false
            end
        end
        return true
    end)
    if not ok then
        return false
    end
    return empty == true
end

local function read_raw_text(raw)
    if raw == nil then
        return nil
    end
    if type(raw) == "string" then
        local trimmed = logic.trim(raw)
        return trimmed ~= "" and trimmed or nil
    end
    local ok, val = pcall(function()
        if raw.Value ~= nil then
            return tostring(raw.Value)
        end
        return tostring(raw)
    end)
    if not ok then
        return nil
    end
    local trimmed = logic.trim(val)
    return trimmed ~= "" and trimmed or nil
end

local function read_identifier_value(raw)
    local text = read_raw_text(raw)
    if text == nil then
        return nil
    end
    return string.lower(text)
end

local function read_item_id_and_prefab(item)
    if item == nil then
        return nil, nil
    end
    local ok, prefab, raw_id = pcall(function()
        local p = item.Prefab
        if p ~= nil and p.Identifier ~= nil then
            return p, p.Identifier
        end
        return nil, nil
    end)
    if not ok or raw_id == nil then
        return nil, nil
    end
    return read_identifier_value(raw_id), prefab
end

local function item_identifier(item)
    local id = read_item_id_and_prefab(item)
    return id
end

local function is_entity_removed(entity)
    if entity == nil then
        return true
    end
    local ok, rem = pcall(function() return entity.Removed == true end)
    return ok and rem == true
end

local function read_entity_id(entity)
    if entity == nil then
        return nil
    end
    local ok, id = pcall(function() return entity.ID end)
    if ok then
        return id
    end
    return nil
end

local function read_item_condition(item)
    if item == nil then
        return nil
    end
    local ok, cond = pcall(function() return item.Condition end)
    if ok and type(cond) == "number" then
        return cond
    end
    return nil
end

local function read_item_condition_pct(item, fallback_cond)
    if item == nil then
        return fallback_cond
    end
    local ok, pct = pcall(function() return item.ConditionPercentage end)
    if ok and type(pct) == "number" then
        return pct
    end
    if fallback_cond ~= nil then
        return fallback_cond
    end
    return read_item_condition(item)
end

local function item_display_name(item)
    if item == nil then
        return "item"
    end
    local ok, name = pcall(function()
        if item.Name ~= nil and tostring(item.Name) ~= "" then
            return tostring(item.Name)
        end
        return nil
    end)
    if ok and name ~= nil then
        return name
    end
    return item_identifier(item) or "item"
end

local function get_component(item, component_name)
    if item == nil then
        return nil
    end
    local ok, comp = pcall(function()
        if item.GetComponentString ~= nil then
            return item.GetComponentString(component_name)
        end
        return nil
    end)
    if ok then
        return comp
    end
    return nil
end

local function get_instance_tags(item)
    local out = {}
    local count = 0
    local seen = {}
    if item == nil then
        return out
    end
    local ok_get, raw_tags = pcall(function()
        if item.GetTags ~= nil then
            return item.GetTags()
        end
        return nil
    end)
    if ok_get and raw_tags ~= nil then
        for _, raw in ipairs(to_list(raw_tags)) do
            local val = read_raw_text(raw)
            if val ~= nil then
                local low = string.lower(val)
                if not seen[low] then
                    seen[low] = true
                    count = count + 1
                    out[count] = val
                end
            end
        end
    end
    local ok_str, tag_str = pcall(function() return item.Tags end)
    if ok_str and type(tag_str) == "string" and tag_str ~= "" then
        for _, tag in ipairs(logic.split_tags(tag_str)) do
            local low = string.lower(tag)
            if not seen[low] then
                seen[low] = true
                count = count + 1
                out[count] = tag
            end
        end
    end
    return out
end

local function has_item_tag(item, tag_name)
    if item == nil then
        return false
    end
    local ok, has = pcall(function()
        if item.HasTag ~= nil then
            if Identifier ~= nil then
                return item.HasTag(Identifier(tag_name))
            end
            return item.HasTag(tag_name)
        end
        return nil
    end)
    if ok and type(has) == "boolean" then
        return has
    end
    local ok2, has2 = pcall(function()
        if item.HasTag ~= nil then
            return item.HasTag(tag_name)
        end
        return nil
    end)
    if ok2 and type(has2) == "boolean" then
        return has2
    end
    local wanted = string.lower(tag_name)
    for _, tag in ipairs(get_instance_tags(item)) do
        if string.lower(tag) == wanted then
            return true
        end
    end
    return false
end

local function get_wanted_ammo(turret_item)
    return logic.get_wanted_from_tags(get_instance_tags(turret_item))
end

local function remove_tag_from_item(item, tag)
    local ok_has, fn = pcall(function() return item.RemoveTag end)
    if not ok_has or fn == nil then
        return false
    end
    local ok = pcall(function()
        if Identifier ~= nil then
            item.RemoveTag(Identifier(tag))
        else
            item.RemoveTag(tag)
        end
    end)
    if ok then
        return true
    end
    local ok2 = pcall(function() item.RemoveTag(tag) end)
    return ok2
end

local function add_tag_to_item(item, tag)
    local ok_has, fn = pcall(function() return item.AddTag end)
    if not ok_has or fn == nil then
        return false
    end
    local ok = pcall(function() item.AddTag(tag) end)
    return ok
end

local function write_wanted_ammo(turret_item, new_identifier)
    if turret_item == nil then
        return false, nil, "no turret item"
    end
    local current_tags = get_instance_tags(turret_item)
    local prev = logic.get_wanted_from_tags(current_tags)
    local kept, removed, added = logic.replace_wanted_in_tags(current_tags, new_identifier)
    if kept == nil then
        return false, prev, "invalid ammo identifier"
    end
    local removed_all = true
    for _, old_tag in ipairs(removed) do
        if not remove_tag_from_item(turret_item, old_tag) then
            removed_all = false
        end
    end
    local added_ok = true
    if added ~= nil then
        added_ok = add_tag_to_item(turret_item, added)
    end
    if not removed_all or not added_ok then
        local ok_str, err = pcall(function()
            turret_item.Tags = table.concat(kept, ",")
        end)
        if not ok_str then
            return false, prev, "could not write tags: " .. tostring(err)
        end
    end
    return true, prev, nil
end

function fill.get_mode(turret_item)
    return logic.get_load_mode_from_tags(get_instance_tags(turret_item))
end

function fill.write_mode(turret_item, mode)
    if turret_item == nil then
        return false, nil, "no turret item"
    end
    local current_tags = get_instance_tags(turret_item)
    local prev = logic.get_load_mode_from_tags(current_tags)
    local kept, removed, added = logic.replace_load_mode_in_tags(current_tags, mode)
    if kept == nil then
        return false, prev, "invalid load mode"
    end
    local removed_all = true
    for _, old_tag in ipairs(removed) do
        if not remove_tag_from_item(turret_item, old_tag) then
            removed_all = false
        end
    end
    local added_ok = true
    if added ~= nil then
        added_ok = add_tag_to_item(turret_item, added)
    end
    if not removed_all or not added_ok then
        local ok_str, err = pcall(function()
            turret_item.Tags = table.concat(kept, ",")
        end)
        if not ok_str then
            return false, prev, "could not write tags: " .. tostring(err)
        end
    end
    return true, prev, nil
end

local function is_same_entity(a, b)
    if a == nil or b == nil then
        return false
    end
    if a == b then
        return true
    end
    local ok, same = pcall(function()
        return a.ID ~= nil and b.ID ~= nil and a.ID == b.ID
    end)
    return ok and same == true
end

local function is_same_submarine(a, b)
    return is_same_entity(a, b)
end

local function is_in_bot_ignored_items(item, character)
    if item == nil or character == nil then
        return false
    end
    local ok_list, ignored_items = pcall(function()
        local ai = character.AIController
        if ai ~= nil and ai.IgnoredItems ~= nil then
            return ai.IgnoredItems
        end
        return nil
    end)
    if ok_list and ignored_items ~= nil then
        for _, ignored in ipairs(to_list(ignored_items)) do
            if ignored ~= nil and is_same_entity(ignored, item) then
                return true
            end
        end
    end
    return false
end

local function is_loader_usable_by_character(loader_item, character)
    if character == nil then
        return true
    end
    if loader_item.IsInteractable ~= nil and loader_item.IsInteractable(character) ~= true then
        return false
    end
    if is_in_bot_ignored_items(loader_item, character) then
        return false
    end
    return true
end

-- Behaviour 2 & P8: turret itself when tagged turretammosource with ItemContainer, else first linkedTo
-- with ItemContainer. When character is given, skips loaders failing IsInteractable or in IgnoredItems.
local function find_loader(turret_item, character)
    if turret_item == nil then
        return nil, nil
    end
    if has_item_tag(turret_item, TURRET_AMMO_SOURCE_TAG) then
        local self_container = get_component(turret_item, "ItemContainer")
        if self_container ~= nil and is_loader_usable_by_character(turret_item, character) then
            return turret_item, self_container
        end
    end
    local ok_links, links = pcall(function() return turret_item.linkedTo end)
    if ok_links and links ~= nil then
        for _, entity in ipairs(to_list(links)) do
            if entity ~= nil and entity.Removed ~= true then
                local container = get_component(entity, "ItemContainer")
                if container ~= nil and is_loader_usable_by_character(entity, character) then
                    return entity, container
                end
            end
        end
    end
    return nil, nil
end

local function read_loader_capacity(container)
    return container.Capacity
end

-- S1: how this loader takes the chosen ammo (logic.loader_mode); nil when its capacity cannot be read. Only a loader
-- with more than one slot has its tags read.
local function get_loader_mode(loader_item, loader_container)
    if loader_item == nil or loader_container == nil then
        return nil
    end
    local ok, capacity = pcall(read_loader_capacity, loader_container)
    if not ok or type(capacity) ~= "number" then
        return nil
    end
    return logic.loader_mode(capacity, capacity > 1 and has_item_tag(loader_item, RAILGUN_AMMO_SOURCE_TAG))
end

local function read_prefab_name(prefab)
    if prefab == nil then
        return nil
    end
    local ok, raw_name = pcall(function() return prefab.Name end)
    if ok and raw_name ~= nil then
        return read_raw_text(raw_name)
    end
    return nil
end

local function item_prefab_display_name(item)
    if item == nil then
        return nil
    end
    local ok, prefab = pcall(function() return item.Prefab end)
    if ok and prefab ~= nil then
        local pname = read_prefab_name(prefab)
        if pname ~= nil then
            return pname
        end
    end
    local ok_n, raw_name = pcall(function() return item.Name end)
    if ok_n and raw_name ~= nil then
        local text = read_raw_text(raw_name)
        if text ~= nil then
            return text
        end
    end
    return item_identifier(item)
end

local function read_contained_descriptors(loader_item)
    local descriptors = {}
    local count = 0
    if loader_item == nil then
        return descriptors
    end
    local ok, items = pcall(function() return loader_item.ContainedItems end)
    if not ok or items == nil then
        return descriptors
    end
    for _, contained in ipairs(to_list(items)) do
        if contained ~= nil and contained.Removed ~= true then
            local cond = 0
            local ok_c, c = pcall(function() return contained.Condition end)
            if ok_c and type(c) == "number" then
                cond = c
            end
            local cond_pct = read_item_condition_pct(contained, cond)
            count = count + 1
            descriptors[count] = {
                identifier = item_identifier(contained),
                name = item_prefab_display_name(contained),
                condition = cond,
                condition_pct = cond_pct,
            }
        end
    end
    return descriptors
end

local function get_sub_items(sub)
    if sub == nil then
        return {}
    end
    local ok, items = pcall(function() return sub.GetItems(false) end)
    if not ok or items == nil then
        return {}
    end
    return to_list(items)
end

local function filter_turrets(items)
    local turrets = {}
    local count = 0
    for _, item in ipairs(items) do
        if item ~= nil and item.Removed ~= true and get_component(item, "Turret") ~= nil then
            count = count + 1
            turrets[count] = item
        end
    end
    return turrets
end

local function collect_sub_turrets(sub)
    local sub_items = get_sub_items(sub)
    local turrets = filter_turrets(sub_items)
    table.sort(turrets, function(a, b)
        return (tonumber(a.ID) or 0) < (tonumber(b.ID) or 0)
    end)
    return turrets, sub_items
end

local function collect_turret_loader_ids(turret_item, loader_ids)
    if has_item_tag(turret_item, TURRET_AMMO_SOURCE_TAG)
        and get_component(turret_item, "ItemContainer") ~= nil then
        local self_id = read_entity_id(turret_item)
        if self_id ~= nil then
            loader_ids[self_id] = true
        end
    end
    local ok_links, links = pcall(function() return turret_item.linkedTo end)
    if ok_links and links ~= nil then
        for _, entity in ipairs(to_list(links)) do
            if entity ~= nil and entity.Removed ~= true
                and get_component(entity, "ItemContainer") ~= nil then
                local eid = read_entity_id(entity)
                if eid ~= nil then
                    loader_ids[eid] = true
                end
            end
        end
    end
end

local function collect_loader_ids(turrets)
    local loader_ids = {}
    for _, turret_item in ipairs(turrets) do
        collect_turret_loader_ids(turret_item, loader_ids)
    end
    return loader_ids
end

local function has_loader_tag(container_item)
    return has_item_tag(container_item, TURRET_AMMO_SOURCE_TAG)
        or has_item_tag(container_item, DEPTH_CHARGE_AMMO_SOURCE_TAG)
end

local function is_in_turret_loader(box, loader_ids)
    local ok, container_item = pcall(function() return box.Container end)
    if not ok or container_item == nil then
        return false
    end
    if loader_ids ~= nil and container_item.ID ~= nil and loader_ids[container_item.ID] then
        return true
    end
    if has_loader_tag(container_item) then
        return true
    end
    return false
end

local function is_other_living_character(entity, bot)
    if entity == nil then
        return false
    end
    local ok_dead, is_dead = pcall(function() return entity.IsDead end)
    if not ok_dead or type(is_dead) ~= "boolean" then
        return false
    end
    if is_dead == true then
        return false
    end
    local ok_rem, removed = pcall(function() return entity.Removed end)
    if ok_rem and removed == true then
        return false
    end
    if bot ~= nil and is_same_entity(entity, bot) then
        return false
    end
    return true
end

-- Behaviour 4: walk RootContainer / ParentInventory.Owner to exclude boxes held by another living character.
local function is_in_other_living_character_inventory(item, bot)
    if item == nil then
        return false
    end
    local current = item
    local ok_root, root = pcall(function() return item.RootContainer end)
    if ok_root and root ~= nil then
        current = root
    end
    local depth = 0
    while current ~= nil and depth < 16 do
        depth = depth + 1
        local ok_owner, owner = pcall(function()
            local inv = current.ParentInventory
            if inv ~= nil then
                return inv.Owner
            end
            return nil
        end)
        if not ok_owner or owner == nil then
            local ok_cont, cont = pcall(function() return current.Container end)
            if not ok_cont or cont == nil or cont == current then
                return false
            end
            current = cont
        else
            if is_other_living_character(owner, bot) then
                return true
            end
            if owner == current then
                return false
            end
            current = owner
        end
    end
    return false
end

local function is_ignored_by_ai(box, character)
    if character == nil then
        return false
    end
    local ok, ignored = pcall(function()
        if box.IgnoreByAI ~= nil then
            return box.IgnoreByAI(character)
        end
        return false
    end)
    if ok and ignored == true then
        return true
    end
    return is_in_bot_ignored_items(box, character)
end

local function can_loader_contain(loader_container, item_or_prefab)
    if loader_container == nil or item_or_prefab == nil then
        return false
    end
    local ok, accepted = pcall(function()
        return loader_container.CanBeContained(item_or_prefab)
    end)
    return ok and accepted == true
end

local function read_world_pos(entity)
    local ok, x, y = pcall(function()
        local pos = entity.WorldPosition
        if pos ~= nil then
            return pos.X, pos.Y
        end
        return nil, nil
    end)
    if ok then
        return x, y
    end
    return nil, nil
end

-- Behaviour 4: candidate box search (called only when a turret has a wanted tag and mismatched loader).
-- Compares prefab identifier before any GetComponentString or tag lookup.
local function find_candidate_box(
    turret_item, loader_item, loader_container, wanted_id, character, sub_items, loader_ids, t
)
    local sub = turret_item.Submarine
    if sub == nil then
        return nil, nil
    end
    local items = sub_items or get_sub_items(sub)
    local matches = {}
    local m_count = 0
    for _, item in ipairs(items) do
        if item ~= nil and item.Removed ~= true and item_identifier(item) == wanted_id then
            local ok_cond, cond = pcall(function() return item.Condition end)
            if ok_cond and type(cond) == "number" and cond > 0 then
                m_count = m_count + 1
                matches[m_count] = { item = item, condition = cond }
            end
        end
    end
    if m_count == 0 then
        return nil, nil
    end
    local ids = loader_ids or collect_loader_ids(filter_turrets(items))
    local candidates = {}
    local c_count = 0
    local turret_id = turret_item.ID
    for i = 1, m_count do
        local match = matches[i]
        local item = match.item
        local bx, by = read_world_pos(item)
        c_count = c_count + 1
        candidates[c_count] = {
            item = item,
            id = item.ID,
            identifier = wanted_id,
            condition = match.condition,
            condition_pct = read_item_condition_pct(item, match.condition),
            removed = false,
            same_submarine = is_same_submarine(item.Submarine, sub),
            -- Send (and gunner search) re-checks CanBeContained on the real item; the panel uses
            -- the ItemPrefab overload (cached per identifier).
            can_be_contained = can_loader_contain(loader_container, item),
            ignored_by_ai = is_ignored_by_ai(item, character),
            in_turret_loader = is_in_turret_loader(item, ids),
            in_other_character_inventory = is_in_other_living_character_inventory(item, character),
            reserved_by_other_turret = logic.is_box_reserved(state, item.ID, turret_id),
            excluded_for_turret = logic.is_box_excluded(state, turret_id, item.ID, t),
            x = bx,
            y = by,
        }
    end
    local lx, ly = read_world_pos(loader_item)
    local best = logic.choose_candidate(candidates, wanted_id, lx, ly)
    return best and best.item or nil, ids
end

local function new_move_item_objective(
    character, box, objective_manager, loader_container, store_removed, base_priority, remove_existing
)
    if move_item_ctor == nil then
        error("AIObjectiveMoveItem type is not registered")
    end
    if character == nil or box == nil or objective_manager == nil or loader_container == nil then
        error("missing required argument for AIObjectiveMoveItem")
    end
    local ok_new, obj = pcall(function()
        return move_item_ctor.__new(character, box, objective_manager, nil, loader_container)
    end)
    if not ok_new or obj == nil then
        local ok_call, obj_call = pcall(function()
            return move_item_ctor(character, box, objective_manager, nil, loader_container)
        end)
        if not ok_call or obj_call == nil then
            error("could not construct AIObjectiveMoveItem: " .. tostring(obj) .. " / " .. tostring(obj_call))
        end
        obj = obj_call
    end
    local do_remove = remove_existing ~= false
    obj.Equip = true
    obj.RemoveExistingWhenNecessary = do_remove
    if do_remove then
        obj.RemoveExistingMax = 1
    end
    obj.StoreRemovedItems = store_removed == true
    if base_priority ~= nil then
        obj.BasePriority = base_priority
    end
    return obj
end

local function is_bot_alive(bot)
    if bot == nil then
        return false
    end
    if bot.Removed == true or bot.IsDead == true then
        return false
    end
    return true
end

local function is_objective_in_collection(collection, target)
    if collection == nil or target == nil then
        return false
    end
    local list, ok = to_list_checked(collection)
    if not ok then
        return true
    end
    for _, obj in ipairs(list) do
        if obj == target then
            return true
        end
    end
    return false
end

-- Is the gunner's operate objective still a live order or top-level objective of its manager?
-- Returns true, false, or nil when it cannot be read. A dismissed or reissued order leaves the old
-- operate objective (and our move inside it) orphaned: AIObjectiveManager.SetOrder only drops it from
-- CurrentOrders, so SubObjectives membership alone cannot tell.
local function is_parent_live(parent)
    if parent == nil then
        return nil
    end
    local ok_mgr, mgr = pcall(function() return parent.objectiveManager end)
    if not ok_mgr or mgr == nil then
        return nil
    end
    local ok_order, is_order = pcall(function() return mgr.IsOrder(parent) end)
    if ok_order and is_order == true then
        return true
    end
    local ok_objs, objs = pcall(function() return mgr.Objectives end)
    if not ok_order or type(is_order) ~= "boolean" or not ok_objs or objs == nil then
        return nil
    end
    local list, ok_iter = to_list_checked(objs)
    if not ok_iter then
        return nil
    end
    for _, obj in ipairs(list) do
        if obj == parent then
            return true
        end
    end
    return false
end

-- Is this the objective its bot is running now? Returns true, false, or nil when it cannot be read.
local function is_parent_current(parent)
    local ok, current = pcall(function() return parent.objectiveManager.CurrentObjective end)
    if not ok or current == nil then
        return nil
    end
    return current == parent
end

-- After a new order the bot runs the old objective until its next sort (up to 1 s). Abandoning a move inside it then
-- makes it dismiss the new order, because AIObjectiveManager.DismissSelf matches by order type only.
function is_parent_replaced(parent)
    return parent ~= nil and is_parent_live(parent) == false and is_parent_current(parent) == true
end

-- Abandons the moves whose release had to wait, which also makes the bot let go of the box, unless another swap has
-- claimed that box meanwhile.
local function finish_late_releases()
    for i = #late_releases, 1, -1 do
        local entry = late_releases[i]
        fill.keep_item_if_player(entry)
        -- A dead bot never changes over.
        if not is_parent_replaced(entry.parent_objective) or not is_bot_alive(entry.bot) then
            table.remove(late_releases, i)
            local obj_completed, obj_abandoned = read_objective_flags(entry.objective)
            if not obj_completed and not obj_abandoned then
                pcall(function()
                    if logic.is_box_reserved(state, entry.box_id, nil) then
                        entry.objective.DropIfFails = false
                    end
                    entry.objective.Abandon = true
                end)
            end
        end
    end
end

-- What can be known about the parent when a swap begins on it: only a parent that was a live order or the bot's
-- current objective then can be judged orphaned later.
local function note_parent(entry)
    entry.parent_was_known = is_parent_live(entry.parent_objective) == true
        or is_parent_current(entry.parent_objective) == true
end

local function is_pending_attached(entry)
    if entry == nil or entry.objective == nil then
        return false
    end
    if entry.via == "gunner" then
        if entry.parent_objective == nil then
            return false
        end
        local ok, subs = pcall(function() return entry.parent_objective.SubObjectives end)
        if not ok then
            return true
        end
        if not is_objective_in_collection(subs, entry.objective) then
            return false
        end
        -- A replaced parent that still runs is left alone until the bot has changed over (is_parent_replaced).
        if entry.parent_was_known == true and is_parent_live(entry.parent_objective) == false
            and is_parent_current(entry.parent_objective) ~= true then
            return false
        end
        return true
    elseif entry.via == "send" or entry.via == "leftover" then
        if entry.objective_manager == nil then
            return false
        end
        local ok, objs = pcall(function() return entry.objective_manager.Objectives end)
        if not ok then
            return true
        end
        return is_objective_in_collection(objs, entry.objective)
    end
    return true
end

-- J1: the manager's live Objectives list, with a callable Add. LuaCs hands the property over as a table copy unless
-- its list type is registered. The type is registered only while the property is read: leaving it registered would
-- change how every other mod sees these lists.
local function read_live_objective_list(obj_mgr)
    local function read()
        local list = obj_mgr.Objectives
        return list ~= nil and list.Add ~= nil and list or nil
    end
    local ok, list = pcall(read)
    if ok and list ~= nil then
        return list
    end
    LuaUserData.RegisterType(OBJECTIVE_LIST_CLASS)
    ok, list = pcall(read)
    LuaUserData.UnregisterType(OBJECTIVE_LIST_CLASS)
    if not ok then
        error(list, 0)
    end
    return list
end

-- J1 & L3: gives a bot a top-level objective. AIObjectiveManager.AddObjective<T> cannot be used: it is generic, and
-- MoonSharp calls it with a null objective, which the game ignores without an error. Confirms directly with
-- to_list_checked so an unreadable list fails closed (is_pending_attached keeps its fail-open behaviour). An
-- objective that may already be in the list is abandoned on a failure, so the bot never runs an untracked swap.
local function add_top_level_objective(obj_mgr, objective)
    local list = read_live_objective_list(obj_mgr)
    if list == nil then
        error("the bot's objective list cannot be changed", 0)
    end
    local function fail_after_add(message)
        pcall(function() objective.Abandon = true end)
        error(message, 0)
    end
    list.Add(objective)
    local ok_read, objs = pcall(function() return obj_mgr.Objectives end)
    if not ok_read then
        fail_after_add("could not confirm the bot got the objective")
    end
    local items, ok_iter = to_list_checked(objs)
    if not ok_iter then
        fail_after_add("could not confirm the bot got the objective")
    end
    for _, obj in ipairs(items) do
        if obj == objective then
            return
        end
    end
    fail_after_add("the bot did not get the objective")
end

local function is_move_item_objective(obj)
    if obj == nil then
        return false
    end
    if LuaUserData ~= nil and LuaUserData.TypeOf ~= nil then
        local ok, type_name = pcall(LuaUserData.TypeOf, obj)
        if ok and type(type_name) == "string" then
            return type_name == MOVE_ITEM_CLASS
        end
    end
    local ok_id, id = pcall(function() return obj.Identifier end)
    if ok_id and id ~= nil then
        return read_identifier_value(id) == "move item"
    end
    return false
end

local function is_our_pending_objective(obj)
    for _, entry in pairs(state.pending) do
        if entry ~= nil and entry.objective == obj then
            return true
        end
    end
    for _, store in pairs(fill.active_store) do
        if store ~= nil and store.objective == obj then
            return true
        end
    end
    return false
end

local function has_foreign_top_level_move_item(obj_mgr)
    local ok_objs, objs = pcall(function() return obj_mgr.Objectives end)
    if not ok_objs or objs == nil then
        return false
    end
    local list, ok_iter = to_list_checked(objs)
    if not ok_iter then
        return false
    end
    for _, obj in ipairs(list) do
        if obj ~= nil and not is_our_pending_objective(obj) and is_move_item_objective(obj) then
            local completed, abandoned = read_objective_flags(obj)
            if not completed and not abandoned then
                return true
            end
        end
    end
    return false
end

local function get_main_sub()
    if Submarine == nil then
        return nil
    end
    local ok, sub = pcall(function() return Submarine.MainSub end)
    if ok then
        return sub
    end
    return nil
end

-- Remember main-sub refill turrets known to have a pick so the think hook can reorder them without scanning items.
-- Forgets a turret only when wanted is cleared (or it is off the main sub); leaves the table alone for non-refill
-- modes so a loader one bot cannot use or read never makes the mod forget a gun.
function reorder.remember(turret_item, wanted, loader_mode)
    if turret_item == nil then
        return
    end
    local turret_id = read_entity_id(turret_item)
    if turret_id == nil then
        return
    end
    if wanted == nil then
        reorder.known_turrets[turret_id] = nil
        return
    end
    if loader_mode ~= logic.LOADER_REFILL then
        return
    end
    local main_sub = get_main_sub()
    if main_sub == nil or not is_same_submarine(turret_item.Submarine, main_sub) then
        reorder.known_turrets[turret_id] = nil
        return
    end
    reorder.known_turrets[turret_id] = turret_item
end

-- Scan 0-based loader slots for the lowest occupied slot, first usable shell of wanted, total occupied count,
-- and (when count_all is true) total usable shells of wanted.
function reorder.scan_slots(inv, cap, wanted, count_all)
    local first_slot, first_item = nil, nil
    local pick_slot, pick_item = nil, nil
    local count = 0
    local wanted_count = 0
    for i = 0, cap - 1 do
        local item = inv.GetItemAt(i)
        if item ~= nil and not is_entity_removed(item) then
            count = count + 1
            if first_slot == nil then
                first_slot = i
                first_item = item
            end
            if wanted ~= nil and (count_all == true or pick_item == nil) then
                local cond = read_item_condition(item)
                if type(cond) == "number" and cond > 0 and item_identifier(item) == wanted then
                    wanted_count = wanted_count + 1
                    if pick_item == nil then
                        pick_slot = i
                        pick_item = item
                    end
                end
            end
        end
    end
    return first_slot, first_item, pick_slot, pick_item, count, wanted_count
end

-- When a refill loader holds a usable pick shell that is not the next shell (lowest occupied slot), swap it into
-- that slot with Inventory.TryPutItem(shell, slot, true, false, character). Judges success by re-reading the loader
-- (never by TryPutItem's return value): that shell must be in the lowest occupied slot and the item count unchanged.
-- On failure logs a rate-limited line and waits reorder.RETRY_WAIT s before retrying that loader; never disables round.
function reorder.loader(loader_item, loader_container, wanted, character, t, turret_id, count_all)
    if disabled_for_round or not is_ai_side() then
        return "skip", nil, nil
    end
    if loader_item == nil or loader_container == nil or wanted == nil or is_entity_removed(loader_item) then
        return "skip", nil, nil
    end
    if get_loader_mode(loader_item, loader_container) ~= logic.LOADER_REFILL then
        return "skip", nil, nil
    end
    local loader_key = read_entity_id(loader_item) or loader_item
    local last_read_fail = reorder.read_waits[loader_key]
    if last_read_fail ~= nil and t >= last_read_fail and (t - last_read_fail) < reorder.RETRY_WAIT then
        return "failed", nil, nil
    end
    local ok_inv, inv, cap = pcall(function()
        return loader_container.Inventory, loader_container.Capacity
    end)
    if not ok_inv then
        reorder.waits[loader_key] = t
        reorder.read_waits[loader_key] = t
        report_error("reorder:" .. tostring(loader_key), inv, false)
        return "failed", nil, nil
    end
    if inv == nil or type(cap) ~= "number" or cap < 2 then
        return "skip", nil, cap
    end
    local ok_slots, first_slot, _, pick_slot, pick_item, before_count, wanted_count = pcall(
        reorder.scan_slots, inv, cap, wanted, count_all
    )
    if not ok_slots then
        reorder.waits[loader_key] = t
        reorder.read_waits[loader_key] = t
        report_error("reorder:" .. tostring(loader_key), first_slot, false)
        return "failed", nil, cap
    end
    reorder.read_waits[loader_key] = nil
    if first_slot == nil then
        return "none", 0, cap
    end
    if pick_item == nil then
        return "no_pick", 0, cap
    end
    if pick_slot == first_slot then
        return "already_first", wanted_count, cap
    end
    local last_fail = reorder.waits[loader_key]
    if last_fail ~= nil and t >= last_fail and (t - last_fail) < reorder.RETRY_WAIT then
        return "waiting", wanted_count, cap
    end
    local ok_put, put_err = pcall(function()
        -- Ignore TryPutItem's return value: it first tries putting the shell inside the occupant.
        inv.TryPutItem(pick_item, first_slot, true, false, character)
    end)
    local ok_after, after_first_slot, after_first_item, _, _, after_count = pcall(
        reorder.scan_slots, inv, cap, nil
    )
    local succeeded = ok_put and ok_after
        and after_first_item ~= nil
        and is_same_entity(after_first_item, pick_item)
        and after_count == before_count
    if succeeded then
        reorder.waits[loader_key] = nil
        if turret_id ~= nil then
            logic.invalidate_cache(state, turret_id)
        end
        return "reordered", wanted_count, cap
    end
    reorder.waits[loader_key] = t
    local err_key = "reorder:" .. tostring(loader_key)
    if logic.is_report_due(error_times, err_key, t, logic.ERROR_INTERVAL) then
        local detail
        if not ok_put then
            detail = tostring(put_err)
        elseif not ok_after then
            detail = tostring(after_first_slot)
        elseif after_count ~= before_count then
            detail = string.format("item count changed (%d -> %d)", before_count, after_count)
        else
            detail = "shell did not move to first slot"
        end
        log_event(t, "error", string.format(
            "could not reorder %s: %s; waiting %d s",
            item_display_name(loader_item), detail, reorder.RETRY_WAIT
        ))
    end
    return "failed", wanted_count, cap
end

-- Once-a-second think reorder for main-sub turrets known to have a pick (covers player-manned guns).
-- Never scans submarine items; reads only those loaders. Never disables the round on error.
function reorder.known_turrets_pass(t)
    local main_sub = get_main_sub()
    if main_sub == nil then
        return
    end
    local ids = {}
    local count = 0
    for turret_id in pairs(reorder.known_turrets) do
        count = count + 1
        ids[count] = turret_id
    end
    for i = 1, count do
        local turret_id = ids[i]
        local turret_item = reorder.known_turrets[turret_id]
        if turret_item ~= nil then
            local ok_one, err_one = pcall(function()
                if is_entity_removed(turret_item) or not is_same_submarine(turret_item.Submarine, main_sub) then
                    reorder.known_turrets[turret_id] = nil
                    return
                end
                local wanted = get_wanted_ammo(turret_item)
                if wanted == nil then
                    reorder.known_turrets[turret_id] = nil
                    return
                end
                local loader_item, loader_container = find_loader(turret_item, nil)
                if loader_item ~= nil and loader_container ~= nil then
                    reorder.loader(loader_item, loader_container, wanted, nil, t, turret_id)
                end
            end)
            if not ok_one then
                report_error("reorder:" .. tostring(turret_id), err_one, false)
            end
        end
    end
end

local function read_round_started()
    return Game.RoundStarted == true
end

-- Picks are saved with the submarine, so one shared scan per main submarine learns them before anyone opens the
-- panel or a bot mans a gun (its entries call reorder.remember). It runs within the scan's budget; a failed one is not
-- repeated. Remembering the submarine itself, not a flag, asks again when a new round (or a switch) brings another
-- one, even if a late think ran between the rounds. Game.RoundStarted may not read true on a server: not asked there.
function reorder.ask_for_first_scan()
    local main_sub = get_main_sub()
    if main_sub == nil or reorder.scanned_sub == main_sub then
        return
    end
    if SERVER ~= true then
        local ok, has_started = pcall(read_round_started)
        if not ok or not has_started then
            return
        end
    end
    reorder.scanned_sub = main_sub
    scan.reset(panel_scan)
    gunner_scan_requested = true
    scan.request_pass(panel_scan)
end

-- Target watch, container checks, top-up slot frees, and store trips for railgun fill.
function fill.read_current_target(turret_comp)
    return turret_comp.currentTarget
end

function fill.reset_target_watch(turret_id)
    if turret_id ~= nil then
        fill.target_watch[turret_id] = nil
    end
end

function fill.observe_target(turret_id, turret_comp, bot_id, t)
    if not fill.target_field_ok or turret_comp == nil then
        fill.target_watch[turret_id] = nil
        return false
    end
    local ok, target = pcall(fill.read_current_target, turret_comp)
    if not ok then
        fill.target_field_ok = false
        fill.target_watch[turret_id] = nil
        patch_status["turret_target"] = "FAILED: " .. tostring(target)
        log_event(t, "error", "could not read Turret.currentTarget: " .. tostring(target)
            .. "; gunner railgun fill is off")
        return false
    end
    if target ~= nil then
        fill.target_watch[turret_id] = { clear_since = nil, last_check = t, bot_id = bot_id }
        return false
    end
    local rec = fill.target_watch[turret_id]
    if rec == nil or rec.bot_id ~= bot_id or t < rec.last_check
        or (t - rec.last_check) > fill.CHECK_GAP_RESET or rec.clear_since == nil then
        fill.target_watch[turret_id] = { clear_since = t, last_check = t, bot_id = bot_id }
        return false
    end
    rec.last_check = t
    return (t - rec.clear_since) >= fill.NO_TARGET_WAIT
end

function fill.turret_has_target(turret_comp, t)
    if turret_comp == nil then
        return false
    end
    if not fill.target_field_ok then
        return true
    end
    local ok, target = pcall(fill.read_current_target, turret_comp)
    if not ok then
        fill.target_field_ok = false
        patch_status["turret_target"] = "FAILED: " .. tostring(target)
        log_event(t, "error", "could not read Turret.currentTarget: " .. tostring(target)
            .. "; gunner railgun fill is off")
        return true
    end
    return target ~= nil
end

function fill.is_character_entity(entity)
    if entity == nil then
        return false
    end
    local ok, is_dead = pcall(function() return entity.IsDead end)
    return ok and type(is_dead) == "boolean"
end

function fill.is_in_character_inventory(item)
    if item == nil then
        return false
    end
    if fill.is_character_entity(item) then
        return true
    end
    local current = item
    local ok_root, root = pcall(function() return item.RootContainer end)
    if ok_root and root ~= nil then
        if fill.is_character_entity(root) then
            return true
        end
        current = root
    end
    local depth = 0
    while current ~= nil and depth < 16 do
        depth = depth + 1
        local ok_owner, owner = pcall(function()
            local inv = current.ParentInventory
            return inv ~= nil and inv.Owner or nil
        end)
        if not ok_owner or owner == nil then
            local ok_cont, cont = pcall(function() return current.Container end)
            if not ok_cont or cont == nil or cont == current then
                return false
            end
            if fill.is_character_entity(cont) then
                return true
            end
            current = cont
        else
            if fill.is_character_entity(owner) then
                return true
            end
            if owner == current then
                return false
            end
            current = owner
        end
    end
    return false
end

function fill.get_source_container(shell, loader_ids)
    if shell == nil then
        return nil
    end
    local ok, cont_item = pcall(function() return shell.Container end)
    if not ok or cont_item == nil or is_entity_removed(cont_item) then
        return nil
    end
    if get_component(cont_item, "ItemContainer") == nil then
        return nil
    end
    if is_in_turret_loader(shell, loader_ids) or get_component(cont_item, "Turret") ~= nil then
        return nil
    end
    if fill.is_in_character_inventory(cont_item) then
        return nil
    end
    return cont_item
end

function fill.call_has_tag(item, tag_arg)
    return item.HasTag(tag_arg)
end

function fill.is_railgun_rack(item)
    if item == nil then
        return false
    end
    local ok, has = pcall(fill.call_has_tag, item, fill.RACK_TAG_ARG)
    if not ok or type(has) ~= "boolean" then
        has = has_item_tag(item, fill.RACK_TAG)
    end
    if has ~= true then
        return false
    end
    return get_component(item, "ItemContainer") ~= nil
end

function fill.read_is_hidden(item)
    return item.IsHidden == true or item.HiddenInGame == true
end

function fill.can_container_take(container_item, shell, bot, turret_item)
    if container_item == nil or shell == nil or is_entity_removed(container_item) then
        return false, nil
    end
    if turret_item ~= nil and not is_same_submarine(container_item.Submarine, turret_item.Submarine) then
        return false, nil
    end
    if has_loader_tag(container_item) or get_component(container_item, "Turret") ~= nil
        or fill.is_in_character_inventory(container_item) then
        return false, nil
    end
    local ok_hid, is_hidden = pcall(fill.read_is_hidden, container_item)
    if ok_hid and is_hidden == true then
        return false, nil
    end
    if not is_loader_usable_by_character(container_item, bot) or is_ignored_by_ai(container_item, bot) then
        return false, nil
    end
    local target_container = get_component(container_item, "ItemContainer")
    if target_container == nil then
        return false, nil
    end
    if not can_loader_contain(target_container, shell) then
        return false, nil
    end
    local ok_put, can_put = pcall(function()
        local inv = target_container.Inventory
        if inv ~= nil and inv.CanBePut ~= nil then
            return inv.CanBePut(shell)
        end
        return false
    end)
    if not ok_put or can_put ~= true then
        return false, nil
    end
    return true, target_container
end

function fill.is_shell_reserved(shell)
    local sid = read_entity_id(shell)
    return sid ~= nil and logic.is_box_reserved(state, sid)
end

function fill.set_wait(record, t, seconds)
    record.wait_since = t
    record.wait_seconds = seconds
end

function fill.is_waiting(record, t)
    if record == nil or record.wait_since == nil then
        return false
    end
    if t < record.wait_since then
        record.wait_since = t
    end
    if (t - record.wait_since) < record.wait_seconds then
        return true
    end
    record.wait_since = nil
    return false
end

-- A shell waits on its own while no rack has room for it, and with all shells of its gun after a failed round.
function fill.is_store_waiting(turret_id, store_entry, t)
    return fill.is_waiting(fill.put_away[turret_id], t) or fill.is_waiting(store_entry, t)
end

function fill.get_put_away(turret_id)
    local record = fill.put_away[turret_id]
    if record == nil then
        record = { failed_rounds = 0, failed_racks = {}, wait_since = nil, wait_seconds = nil }
        fill.put_away[turret_id] = record
    end
    return record
end

function fill.clear_store_queue(turret_id)
    fill.store_queue[turret_id] = nil
    fill.put_away[turret_id] = nil
    fill.leftover_idle_since[turret_id] = nil
end

-- A shell got into a rack: no queued shell of this gun waits any longer, or stays given up. The failed racks stay
-- failed, so the other shells go straight to one that works.
function fill.note_put_away(turret_id)
    local q = fill.store_queue[turret_id]
    if q == nil then
        fill.put_away[turret_id] = nil
        return
    end
    local record = fill.put_away[turret_id]
    if record ~= nil then
        record.failed_rounds = 0
        record.wait_since = nil
    end
    for i = 1, #q do
        q[i].wait_since = nil
        q[i].leftover_fails = 0
        q[i].leftover_given_up = false
    end
end

-- Is there a queued shell a bot can be sent for now? Waiting and reserved shells do not hold up anything else.
function fill.has_pending_store(turret_id, t)
    local q = fill.store_queue[turret_id]
    if q == nil then
        return false
    end
    for i = 1, #q do
        local entry = q[i]
        if entry ~= nil and not fill.is_store_waiting(turret_id, entry, t)
            and not fill.is_shell_reserved(entry.shell) then
            return true
        end
    end
    return false
end

-- A queued shell can be loaded again before it was put away; it is queued anew when it comes out, never twice.
function fill.forget_queued_shell(shell)
    for turret_id, q in pairs(fill.store_queue) do
        for i = #q, 1, -1 do
            if is_same_entity(q[i].shell, shell) then
                table.remove(q, i)
            end
        end
        if #q == 0 then
            fill.store_queue[turret_id] = nil
        end
    end
end

function fill.enqueue_store(turret_id, shell, container_item, store_item_bot, removed_by, turret_item)
    if turret_id == nil or shell == nil then
        return
    end
    fill.forget_queued_shell(shell)
    local q = fill.store_queue[turret_id]
    if q == nil then
        if fill.active_store[turret_id] == nil then
            fill.put_away[turret_id] = nil
        end
        q = {}
        fill.store_queue[turret_id] = q
    end
    local called_bots = {}
    if store_item_bot ~= nil then
        local bid = read_entity_id(store_item_bot) or store_item_bot
        called_bots[bid] = true
    end
    q[#q + 1] = {
        shell = shell,
        container_item = container_item,
        turret_item = turret_item,
        removed_by = removed_by,
        store_item_called_by = called_bots,
        fail_count = 0,
        wait_since = nil,
        wait_seconds = nil,
        leftover_fails = 0,
        leftover_given_up = false,
    }
end

function fill.requeue_store_front(turret_id, store_entry, pos)
    if turret_id == nil or store_entry == nil or store_entry.shell == nil then
        return
    end
    local q = fill.store_queue[turret_id]
    if q == nil then
        fill.store_queue[turret_id] = { store_entry }
    else
        local idx = tonumber(pos) or 1
        if idx < 1 then
            idx = 1
        elseif idx > #q + 1 then
            idx = #q + 1
        end
        table.insert(q, idx, store_entry)
    end
end

function fill.call_store_item_once(bot, store_entry)
    if store_entry == nil or not is_bot_alive(bot) or fill.is_player_controlled(bot) then
        return
    end
    local called_bots = store_entry.store_item_called_by
    if called_bots == nil then
        called_bots = {}
        store_entry.store_item_called_by = called_bots
    end
    local bid = read_entity_id(bot) or bot
    if called_bots[bid] == true then
        return
    end
    called_bots[bid] = true
    pcall(function()
        if bot.AIController ~= nil and bot.AIController.StoreItem ~= nil then
            bot.AIController.StoreItem(store_entry.shell)
        end
    end)
end

function fill.is_shell_forgettable(shell, bot)
    if shell == nil or is_entity_removed(shell) then
        return true
    end
    local cond = read_item_condition(shell)
    if type(cond) ~= "number" or cond <= 0 then
        return true
    end
    local ok_c, cont = pcall(function() return shell.Container end)
    if ok_c and cont ~= nil then
        return true
    end
    local ok_o, owner = pcall(function()
        return shell.ParentInventory ~= nil and shell.ParentInventory.Owner or nil
    end)
    if ok_o and owner ~= nil
        and (bot == nil or not is_same_entity(owner, bot) or fill.is_player_controlled(bot)) then
        return true
    end
    return false
end

function fill.is_container_failed(turret_id, container_item)
    local record = fill.put_away[turret_id]
    if record == nil or container_item == nil then
        return false
    end
    return record.failed_racks[read_entity_id(container_item) or container_item] == true
end

function fill.choose_store_container(turret_id, store_entry, turret_item, bot)
    if store_entry == nil or store_entry.shell == nil then
        return nil, nil
    end
    local shell = store_entry.shell
    if store_entry.container_item ~= nil and not fill.is_container_failed(turret_id, store_entry.container_item) then
        local can_take, target_container = fill.can_container_take(
            store_entry.container_item, shell, bot, turret_item
        )
        if can_take then
            return store_entry.container_item, target_container
        end
    end
    local main_sub = get_main_sub()
    local main_sub_id = read_entity_id(main_sub)
    if main_sub == nil or main_sub_id == nil then
        return nil, nil
    end
    if turret_item ~= nil and not is_same_submarine(turret_item.Submarine, main_sub) then
        return nil, nil
    end
    local pub = scan.get_published(panel_scan, main_sub_id)
    local racks = pub ~= nil and pub.railgun_racks or nil
    if type(racks) ~= "table" or #racks == 0 then
        return nil, nil
    end
    local sx, sy = read_world_pos(shell)
    if type(sx) ~= "number" or type(sy) ~= "number" then
        sx, sy = read_world_pos(turret_item)
    end
    local best_item, best_container = nil, nil
    local best_dist = math.huge
    local best_id = math.huge
    for i = 1, #racks do
        local rack = racks[i]
        if rack ~= nil and not fill.is_container_failed(turret_id, rack)
            and has_item_tag(rack, fill.RACK_TAG) then
            local can_take, target_container = fill.can_container_take(rack, shell, bot, turret_item)
            if can_take then
                local rx, ry = read_world_pos(rack)
                local dist = math.huge
                if type(sx) == "number" and type(sy) == "number"
                    and type(rx) == "number" and type(ry) == "number" then
                    local dx = rx - sx
                    local dy = ry - sy
                    dist = dx * dx + dy * dy
                end
                local rid = tonumber(read_entity_id(rack)) or math.huge
                if best_item == nil or dist < best_dist or (dist == best_dist and rid < best_id) then
                    best_item = rack
                    best_container = target_container
                    best_dist = dist
                    best_id = rid
                end
            end
        end
    end
    return best_item, best_container
end

-- No rack can take the shell now: asks the game once, and looks again after the wait. When racks failed before, every
-- shell of the gun waits, and then the failed racks are tried again.
function fill.wait_for_room(turret_id, store_entry, bot, t)
    fill.call_store_item_once(bot, store_entry)
    local record = fill.put_away[turret_id]
    if record ~= nil and next(record.failed_racks) ~= nil then
        record.failed_racks = {}
        fill.set_wait(record, t, fill.STORE_RETRY_WAIT)
    else
        fill.set_wait(store_entry, t, fill.STORE_RETRY_WAIT)
    end
end

function fill.pop_next_store_item(turret_id, turret_item, bot, t)
    local q = fill.store_queue[turret_id]
    if q == nil then
        return nil, nil, nil, nil
    end
    local idx = 1
    while idx <= #q do
        local entry = q[idx]
        if entry == nil then
            table.remove(q, idx)
        elseif fill.is_store_waiting(turret_id, entry, t) or fill.is_shell_reserved(entry.shell) then
            idx = idx + 1
        elseif fill.is_shell_forgettable(entry.shell, bot) then
            table.remove(q, idx)
        else
            local chosen_item, target_container = fill.choose_store_container(turret_id, entry, turret_item, bot)
            if chosen_item ~= nil and target_container ~= nil then
                table.remove(q, idx)
                if #q == 0 then
                    fill.store_queue[turret_id] = nil
                    fill.leftover_idle_since[turret_id] = nil
                end
                return entry, target_container, chosen_item, idx
            end
            fill.wait_for_room(turret_id, entry, bot, t)
            idx = idx + 1
        end
    end
    if #q == 0 then
        fill.clear_store_queue(turret_id)
    end
    return nil, nil, nil, nil
end

function fill.snapshot_loader_items(loader_item, wanted)
    local out = {}
    local count = 0
    if loader_item == nil then
        return out
    end
    local ok, items = pcall(function() return loader_item.ContainedItems end)
    if not ok or items == nil then
        return out
    end
    for _, item in ipairs(to_list(items)) do
        if item ~= nil and not is_entity_removed(item) then
            local cond = read_item_condition(item)
            if type(cond) == "number" and cond > 0 and item_identifier(item) ~= wanted then
                count = count + 1
                out[count] = item
            end
        end
    end
    return out
end

function fill.detect_first_trip_removed(turret_id, entry)
    if entry == nil or entry.before_items == nil or entry.turret_item == nil then
        return
    end
    if fill.get_mode(entry.turret_item) ~= logic.LOAD_MODE_FILL then
        return
    end
    for _, old_item in ipairs(entry.before_items) do
        if old_item ~= nil and not is_entity_removed(old_item) then
            local cond = read_item_condition(old_item)
            if type(cond) == "number" and cond > 0 then
                local ok_loose, is_loose = pcall(function()
                    return old_item.Container == nil and old_item.ParentInventory == nil
                end)
                if ok_loose and is_loose then
                    fill.enqueue_store(
                        turret_id, old_item, entry.source_container_item, entry.bot, entry.bot, entry.turret_item
                    )
                    return
                end
            end
        end
    end
end

function fill.is_held_by_bot(bot, shell)
    if bot == nil or shell == nil then
        return false
    end
    if load_item.is_held_by_bot(bot, shell) then
        return true
    end
    local ok_own, owned = pcall(function()
        if shell.IsOwnedBy ~= nil then
            return shell.IsOwnedBy(bot)
        end
        return false
    end)
    if ok_own and owned == true then
        return true
    end
    local ok_inv, owner = pcall(function()
        return shell.ParentInventory ~= nil and shell.ParentInventory.Owner or nil
    end)
    return ok_inv and owner ~= nil and is_same_entity(owner, bot)
end

function fill.is_item_in_loader_slots(inv, cap, target)
    for i = 0, cap - 1 do
        local it = inv.GetItemAt(i)
        if it ~= nil and is_same_entity(it, target) then
            return true
        end
    end
    return false
end

function fill.is_own_shell_in_loader(loader_item, box)
    if loader_item == nil or box == nil or is_entity_removed(loader_item) or is_entity_removed(box) then
        return false
    end
    local cond = read_item_condition(box)
    if type(cond) ~= "number" or cond <= 0 then
        return false
    end
    local ok_items, items = pcall(function() return loader_item.ContainedItems end)
    if ok_items and items ~= nil then
        for _, it in ipairs(to_list(items)) do
            if it ~= nil and is_same_entity(it, box) then
                return true
            end
        end
    end
    local ok_cont, cont = pcall(function() return box.Container end)
    return ok_cont and cont ~= nil and is_same_entity(cont, loader_item)
end

function fill.fail_topup_drop(turret_id, entry, t, detail)
    local err_key = "drop:" .. tostring(turret_id)
    if logic.is_report_due(error_times, err_key, t, logic.ERROR_INTERVAL) then
        log_event(t, "error", string.format(
            "could not drop shell from %s: %s",
            item_display_name(entry.loader_item), tostring(detail)
        ))
    end
    release_pending_swap(turret_id, t, "drop failed", false, true)
    logic.set_topup_wait(state, turret_id, t, logic.TOPUP_WAIT_SECONDS)
    fill.reset_target_watch(turret_id)
    if fill.send_jobs[turret_id] ~= nil then
        fill.record_send_trip_failure(turret_id, t)
    end
end

function fill.drop_for_pending_topups(t)
    local ids = nil
    for turret_id, entry in pairs(state.pending) do
        if entry ~= nil and entry.is_top_up == true then
            if ids == nil then
                ids = {}
            end
            ids[#ids + 1] = turret_id
        end
    end
    if ids == nil then
        return
    end
    for i = 1, #ids do
        local turret_id = ids[i]
        local entry = state.pending[turret_id]
        if entry ~= nil and entry.is_top_up == true and entry.loader_item ~= nil
            and not is_entity_removed(entry.loader_item) and fill.is_held_by_bot(entry.bot, entry.box) then
            local loader_container = get_component(entry.loader_item, "ItemContainer")
            local ok_inv, inv, cap = pcall(function()
                return loader_container ~= nil and loader_container.Inventory or nil,
                    loader_container ~= nil and loader_container.Capacity or nil
            end)
            if not ok_inv or inv == nil or type(cap) ~= "number" or cap < 2 then
                fill.fail_topup_drop(turret_id, entry, t, not ok_inv and inv or "loader inventory unavailable")
            else
                local ok_slots_scan, has_free, victim_slot, victim_item = pcall(function()
                    local free = false
                    local v_slot, v_item = nil, nil
                    for slot = 0, cap - 1 do
                        local it = inv.GetItemAt(slot)
                        if it == nil or is_entity_removed(it) then
                            free = true
                        else
                            local cond = read_item_condition(it)
                            local is_usable_wanted = type(cond) == "number" and cond > 0
                                and item_identifier(it) == entry.wanted
                            if not is_usable_wanted then
                                v_slot = slot
                                v_item = it
                            end
                        end
                    end
                    return free, v_slot, v_item
                end)
                if not ok_slots_scan then
                    fill.fail_topup_drop(turret_id, entry, t, has_free)
                elseif not has_free and victim_item ~= nil then
                    local ok_drop, drop_err = pcall(function()
                        victim_item.Drop(nil)
                    end)
                    local ok_verify, slot_free, shell_out = pcall(function()
                        local at_slot = inv.GetItemAt(victim_slot)
                        local is_free = at_slot == nil or is_entity_removed(at_slot)
                        local still_in = fill.is_item_in_loader_slots(inv, cap, victim_item)
                        local still_cont = victim_item.Container ~= nil
                            and is_same_entity(victim_item.Container, entry.loader_item)
                        return is_free, not still_in and not still_cont
                    end)
                    if ok_drop and ok_verify and slot_free == true and shell_out == true then
                        local v_cond = read_item_condition(victim_item)
                        if type(v_cond) == "number" and v_cond > 0 then
                            fill.enqueue_store(
                                turret_id, victim_item, entry.source_container_item, nil, entry.bot, entry.turret_item
                            )
                        end
                    else
                        local detail = not ok_drop and drop_err
                            or (not ok_verify and slot_free or "slot was not freed")
                        fill.fail_topup_drop(turret_id, entry, t, detail)
                    end
                end
            end
        end
    end
end

-- Returns true, or false and the error; the shell is back in its queue then.
function fill.start_store_trip(
    turret_id, turret_item, bot, via, parent_objective, obj_mgr,
    store_entry, target_container, target_container_item, t, queue_pos
)
    local base_priority = (via == "send" or via == "leftover") and SEND_BASE_PRIORITY or nil
    local ok_obj, move_obj = pcall(
        new_move_item_objective, bot, store_entry.shell, obj_mgr, target_container, false, base_priority, false
    )
    local function put_back()
        fill.call_store_item_once(bot, store_entry)
        fill.set_wait(store_entry, t, fill.STORE_RETRY_WAIT)
        fill.requeue_store_front(turret_id, store_entry, queue_pos)
    end
    if not ok_obj then
        put_back()
        return false, move_obj
    end
    if via == "gunner" then
        parent_objective.AddSubObjective(move_obj)
    else
        local ok_add, add_err = pcall(add_top_level_objective, obj_mgr, move_obj)
        if not ok_add then
            put_back()
            return false, add_err
        end
    end
    local active = {
        started_at = t,
        turret_id = turret_id,
        turret_name = item_display_name(turret_item),
        turret_item = turret_item,
        shell = store_entry.shell,
        container_item = store_entry.container_item,
        target_container_item = target_container_item or store_entry.container_item,
        store_entry = store_entry,
        queue_pos = queue_pos or 1,
        bot = bot,
        bot_id = bot.ID,
        bot_name = tostring(bot.Name or "bot"),
        via = via,
        objective = move_obj,
        parent_objective = parent_objective,
        objective_manager = obj_mgr,
        last_preempt_check = nil,
        last_preempt_spare_check = nil,
    }
    if parent_objective ~= nil then
        note_parent(active)
    end
    fill.active_store[turret_id] = active
    fill.leftover_idle_since[turret_id] = nil
    fill.reset_target_watch(turret_id)
    return true, nil
end

function fill.release_store(turret_id, clear_only)
    local active = fill.active_store[turret_id]
    if active == nil then
        return
    end
    local obj_completed, obj_abandoned = read_objective_flags(active.objective)
    if active.objective ~= nil and not obj_completed and not obj_abandoned then
        if is_parent_replaced(active.parent_objective) then
            late_releases[#late_releases + 1] = active
        else
            fill.abandon_move(active)
        end
    end
    fill.active_store[turret_id] = nil
    fill.leftover_idle_since[turret_id] = nil
    if clear_only ~= true and not fill.is_shell_forgettable(active.shell, active.bot) then
        fill.requeue_store_front(turret_id, active.store_entry, active.queue_pos)
    end
    local last = gunner_checks[turret_id]
    if last ~= nil then
        last.recheck = true
    end
    fill.reset_target_watch(turret_id)
end

function fill.release_all_stores(clear_only)
    local ids = {}
    local count = 0
    for turret_id in pairs(fill.active_store) do
        count = count + 1
        ids[count] = turret_id
    end
    for i = 1, count do
        fill.release_store(ids[i], clear_only)
    end
end

function fill.has_ended_store(turret_id)
    local active = fill.active_store[turret_id]
    if active == nil then
        return false
    end
    local completed, abandoned = read_objective_flags(active.objective)
    return completed or abandoned
end

local function begin_swap(
    turret_item, loader_item, wanted, bot, box, via, move_obj, parent_objective, obj_mgr, t, swap_opts
)
    local turret_id = turret_item.ID
    local turret_name = item_display_name(turret_item)
    local bot_name = tostring(bot.Name or "bot")
    local loader_mode = get_loader_mode(loader_item, get_component(loader_item, "ItemContainer"))
    local opts = type(swap_opts) == "table" and swap_opts or {}
    state.nuclear_failures[turret_id] = nil
    logic.start_pending_swap(state, turret_id, t, {
        turret_name = turret_name,
        wanted = wanted,
        bot_id = bot.ID,
        bot_name = bot_name,
        bot = bot,
        box = box,
        box_id = box.ID,
        via = via,
        objective = move_obj,
        parent_objective = parent_objective,
        objective_manager = obj_mgr,
        turret_item = turret_item,
        loader_item = loader_item,
        is_refill = loader_mode == logic.LOADER_REFILL,
        is_top_up = opts.is_top_up == true,
        source_container_item = opts.source_container_item,
        before_items = opts.before_items,
    })
    if parent_objective ~= nil and state.pending[turret_id] ~= nil then
        note_parent(state.pending[turret_id])
    end
    fill.leftover_idle_since[turret_id] = nil
    fill.reset_target_watch(turret_id)
    logic.invalidate_cache(state, turret_id)
    load_item.clear_cache()
    log_event(t, "start", string.format(
        "swap start: %s (#%s) -> %s (box #%s, bot %s, via %s)",
        turret_name, tostring(turret_id), wanted, tostring(box.ID), bot_name, via
    ))
end

-- A new order replaces the gunner's operate objective, and after the bot's next sort the game never runs the old one
-- again. The swap moves to the new objective, for the same box, which the bot keeps if it already carries it.
-- Returns true, or false and the reason.
local function carry_over_swap(entry, turret_id, objective, t)
    local box = entry.box
    if box == nil or is_entity_removed(box) or (read_item_condition(box) or 0) <= 0 then
        return false, "box gone or empty"
    end
    if is_ignored_by_ai(box, entry.bot) then
        return false, "box ignored by the bot"
    end
    if is_in_other_living_character_inventory(box, entry.bot) then
        return false, "box taken by someone else"
    end
    local loader_item, loader_container = find_loader(entry.turret_item, entry.bot)
    if loader_item == nil or loader_container == nil then
        return false, "no usable loader"
    end
    -- The gun may have another loader now (the first became unusable for the bot, or it ignores it). A swap goes on
    -- only into a loader of the same kind, and requiring the exact same loader for a carried-over railgun swap is a
    -- deliberate limit: the poll and the reorder read the loader the swap was started for, and multi-loader railguns
    -- are rare community subs. Any other swap is released, and the gun's next check starts from the loader it has now.
    local loader_mode = get_loader_mode(loader_item, loader_container)
    local is_refill = loader_mode == logic.LOADER_REFILL
    local loader_id = read_entity_id(loader_item)
    local is_same_loader = loader_id ~= nil and loader_id == read_entity_id(entry.loader_item)
    if not logic.is_loader_mode_acted_on(loader_mode) or is_refill ~= (entry.is_refill == true)
        or (is_refill and not is_same_loader) then
        return false, "loader changed"
    end
    local is_top_up = entry.is_top_up == true
    if is_top_up and fill.get_mode(entry.turret_item) ~= logic.LOAD_MODE_FILL then
        return false, "mode changed"
    end
    local contained = read_contained_descriptors(loader_item)
    local store_removed = not is_top_up and logic.should_store_removed(is_refill, contained)
    local remove_existing = not is_top_up
    local ok, move_obj = pcall(
        new_move_item_objective,
        entry.bot, box, objective.objectiveManager, loader_container, store_removed, nil, remove_existing
    )
    if not ok then
        return false, "could not build the move: " .. tostring(move_obj)
    end
    -- First, so the bot does not walk back to the gun before it goes on.
    objective.AddSubObjective(move_obj, true)
    -- Abandoning a move otherwise drops the carried box (AIObjectiveMoveItem.OnAbandon).
    pcall(function()
        entry.objective.DropIfFails = false
        entry.objective.Abandon = true
    end)
    entry.objective = move_obj
    entry.loader_item = loader_item
    entry.parent_objective = objective
    note_parent(entry)
    log_event(t, "carried_over", string.format(
        "swap goes on under a new order: %s (#%s) -> %s (bot %s)",
        tostring(entry.turret_name), tostring(turret_id), tostring(entry.wanted), tostring(entry.bot_name)
    ))
    return true
end

-- The operate objective the bot runs now, when it is another one than the swap's and works the same turret.
local function find_new_parent(entry, turret_id)
    local ok, current, item_id = pcall(function()
        local objective = entry.parent_objective.objectiveManager.CurrentObjective
        return objective, objective.Component.Item.ID
    end)
    if ok and item_id == turret_id and current ~= entry.parent_objective then
        return current
    end
    return nil
end

function fill.carry_over_store(active, objective)
    if active == nil or fill.is_shell_forgettable(active.shell, active.bot) then
        return false
    end
    local target_item = active.target_container_item or active.container_item
    local can_take, target_container = fill.can_container_take(
        target_item, active.shell, active.bot, active.turret_item
    )
    if not can_take then
        return false
    end
    local ok, move_obj = pcall(
        new_move_item_objective,
        active.bot, active.shell, objective.objectiveManager, target_container, false, nil, false
    )
    if not ok then
        return false
    end
    objective.AddSubObjective(move_obj, true)
    pcall(function()
        active.objective.DropIfFails = false
        active.objective.Abandon = true
    end)
    active.objective = move_obj
    active.parent_objective = objective
    note_parent(active)
    return true
end

function fill.mark_failed_rack(turret_id, active)
    local rack = active.target_container_item
    if rack ~= nil then
        fill.get_put_away(turret_id).failed_racks[read_entity_id(rack) or rack] = true
    end
end

-- The trips for a shell failed. All queued shells of the gun wait together, and the wait doubles with each failed round
-- until a carry succeeds, so a rack nobody can reach costs the bot one round per wait, however many shells there are.
-- The shell goes to the back, so one that cannot be reached itself does not hold up the others.
function fill.end_failed_round(turret_id, active, t)
    local se = active.store_entry
    local record = fill.get_put_away(turret_id)
    record.failed_rounds = record.failed_rounds + 1
    fill.set_wait(record, t, math.min(
        fill.STORE_RETRY_WAIT * 2 ^ (record.failed_rounds - 1), fill.STORE_RETRY_WAIT_MAX
    ))
    -- The next round goes on with the racks not tried yet, or starts over when there are none.
    if fill.choose_store_container(turret_id, se, active.turret_item, active.bot) == nil then
        record.failed_racks = {}
    end
    se.fail_count = 0
    fill.requeue_store_front(turret_id, se, math.huge)
end

function fill.handle_leftover_failure(turret_id, active, t)
    local se = active.store_entry
    if se == nil or fill.is_shell_forgettable(active.shell, active.bot) then
        return
    end
    fill.end_failed_round(turret_id, active, t)
    se.leftover_fails = (se.leftover_fails or 0) + 1
    if se.leftover_fails >= fill.MAX_LEFTOVER_FAILS then
        fill.call_store_item_once(active.bot, se)
        se.leftover_given_up = true
        for _, entry in ipairs(fill.store_queue[turret_id]) do
            if entry.leftover_given_up ~= true then
                return
            end
        end
        fill.put_away[turret_id] = nil -- all are left to the next gunner or Send, who need not wait
    end
end

function fill.handle_store_failure(turret_id, active, t)
    fill.call_store_item_once(active.bot, active.store_entry)
    fill.end_failed_round(turret_id, active, t)
end

function fill.poll_store(turret_id, t)
    local active = fill.active_store[turret_id]
    if active == nil then
        return "none"
    end
    local obj_completed, obj_abandoned = read_objective_flags(active.objective)
    local bot_alive = is_bot_alive(active.bot)
    local attached = is_pending_attached(active)
    local ok_c, cont = pcall(function() return active.shell ~= nil and active.shell.Container or nil end)
    local in_container = ok_c and cont ~= nil
    local forgettable = fill.is_shell_forgettable(active.shell, active.bot)
    local function finish()
        fill.active_store[turret_id] = nil
        fill.leftover_idle_since[turret_id] = nil
        local last = gunner_checks[turret_id]
        if last ~= nil then
            last.recheck = true
        end
        fill.reset_target_watch(turret_id)
    end
    if obj_completed then
        finish()
        if in_container then
            fill.note_put_away(turret_id)
        elseif not forgettable then
            fill.mark_failed_rack(turret_id, active)
            if active.via == "leftover" then
                fill.handle_leftover_failure(turret_id, active, t)
            else
                fill.handle_store_failure(turret_id, active, t)
            end
        end
        return "completed"
    end
    if forgettable then
        pcall(function()
            active.objective.DropIfFails = false
            active.objective.Abandon = true
        end)
        finish()
        if in_container and is_same_entity(cont, active.target_container_item) then
            fill.note_put_away(turret_id)
        elseif fill.store_queue[turret_id] == nil then
            fill.put_away[turret_id] = nil
        end
        return "forgotten"
    end
    -- A shell in the player's hands is forgettable, so it was let go above. This one still lies on the floor.
    local has_player = fill.is_player_controlled(active.bot)
    if not bot_alive or has_player then
        fill.abandon_move(active)
        finish()
        if not fill.is_shell_forgettable(active.shell, active.bot) then
            fill.requeue_store_front(turret_id, active.store_entry, active.queue_pos)
        end
        if active.via == "send" and fill.send_jobs[turret_id] ~= nil then
            fill.end_send_job(turret_id, t, bot_alive and "player took over" or "bot dead or removed", false)
        end
        return "interrupted"
    end
    if obj_abandoned or (t - active.started_at) >= logic.SWAP_TIMEOUT then
        if not obj_abandoned then
            pcall(function() active.objective.Abandon = true end)
        end
        fill.mark_failed_rack(turret_id, active)
        if active.via == "leftover" then
            finish()
            fill.handle_leftover_failure(turret_id, active, t)
            return obj_abandoned and "abandoned" or "timeout"
        end
        local se = active.store_entry
        if se ~= nil then
            se.fail_count = (se.fail_count or 0) + 1
        end
        finish()
        if se ~= nil and not fill.is_shell_forgettable(active.shell, active.bot) then
            if se.fail_count < fill.MAX_STORE_FAILURES
                and fill.choose_store_container(turret_id, se, active.turret_item, active.bot) ~= nil then
                fill.requeue_store_front(turret_id, se, active.queue_pos)
            else
                fill.handle_store_failure(turret_id, active, t)
            end
        end
        return obj_abandoned and "abandoned" or "timeout"
    end
    if not attached then
        if active.via == "gunner" then
            local new_parent = find_new_parent(active, turret_id)
            if new_parent ~= nil and fill.carry_over_store(active, new_parent) then
                return "pending"
            end
        end
        pcall(function() active.objective.Abandon = true end)
        finish()
        if active.via == "leftover" then
            fill.handle_leftover_failure(turret_id, active, t)
        else
            if not fill.is_shell_forgettable(active.shell, active.bot) then
                fill.requeue_store_front(turret_id, active.store_entry, active.queue_pos)
            end
            if active.via == "send" and fill.send_jobs[turret_id] ~= nil then
                fill.end_send_job(turret_id, t, "store trip interrupted", false)
            end
        end
        return "interrupted"
    end
    if active.via == "leftover" and fill.is_bot_gunner_on_gun(active.turret_item) then
        fill.release_store(turret_id, false)
        return "released"
    end
    return "pending"
end

function fill.poll_all_stores(t)
    local ids = {}
    local count = 0
    for turret_id in pairs(fill.active_store) do
        count = count + 1
        ids[count] = turret_id
    end
    for i = 1, count do
        fill.poll_store(ids[i], t)
    end
end

local function poll_turret_pending(turret_id, t)
    local entry = state.pending[turret_id]
    if entry == nil then
        return "none"
    end
    local loader_has_wanted = false
    local own_shell_in_loader = false
    local loader_full_of_wanted = false
    if entry.loader_item ~= nil and entry.loader_item.Removed ~= true then
        local contained = read_contained_descriptors(entry.loader_item)
        loader_has_wanted = logic.has_wanted_loaded(entry.wanted, contained)
        if entry.is_top_up == true then
            own_shell_in_loader = fill.is_own_shell_in_loader(entry.loader_item, entry.box)
            local l_cont = get_component(entry.loader_item, "ItemContainer")
            local ok_cap, cap = pcall(read_loader_capacity, l_cont)
            if ok_cap and type(cap) == "number" and cap >= 1 then
                loader_full_of_wanted = logic.count_usable_wanted(entry.wanted, contained) >= cap
            end
        end
    end
    local obj_completed, obj_abandoned = read_objective_flags(entry.objective)
    local bot_alive = is_bot_alive(entry.bot)
    local attached = is_pending_attached(entry)
    local outcome = logic.classify_pending_swap(
        entry, t, loader_has_wanted, obj_completed, obj_abandoned, attached, bot_alive,
        own_shell_in_loader, loader_full_of_wanted
    )
    local is_top_up = entry.is_top_up == true
    local is_send_job = entry.via == "send" and fill.send_jobs[turret_id] ~= nil
    if bot_alive and fill.is_player_controlled(entry.bot) and outcome ~= "completed"
        and outcome ~= "completed_lost" and outcome ~= "externally_satisfied" then
        outcome = "player_took_over"
    end
    if outcome == "completed" then
        if is_top_up and not obj_completed and entry.objective ~= nil then
            pcall(function()
                entry.objective.DropIfFails = false
                entry.objective.Abandon = true
            end)
        end
        local reorder_res = nil
        if entry.is_refill == true and entry.loader_item ~= nil and entry.loader_item.Removed ~= true then
            reorder_res = reorder.loader(
                entry.loader_item, get_component(entry.loader_item, "ItemContainer"),
                entry.wanted, entry.bot, t, turret_id
            )
        end
        if not is_top_up and entry.is_refill == true then
            fill.detect_first_trip_removed(turret_id, entry)
        end
        clear_pending(turret_id, entry)
        fill.reset_target_watch(turret_id)
        logic.invalidate_cache(state, turret_id)
        if is_send_job then
            fill.send_jobs[turret_id].consecutive_failures = 0
            logic.clear_backoff(state, turret_id)
        end
        local not_first = entry.is_refill == true
            and reorder_res ~= "reordered" and reorder_res ~= "already_first"
            and ", not yet the next shot" or ""
        log_event(t, "completed", string.format(
            "swap completed: %s (#%s) loaded %s%s",
            tostring(entry.turret_name), tostring(turret_id), tostring(entry.wanted), not_first
        ))
    elseif outcome == "completed_lost" then
        clear_pending(turret_id, entry)
        fill.reset_target_watch(turret_id)
        logic.invalidate_cache(state, turret_id)
        if is_top_up or is_send_job then
            if entry.box_id ~= nil then
                logic.exclude_box(state, turret_id, entry.box_id, t, logic.BOX_EXCLUSION_SECONDS)
            end
        end
        if is_top_up then
            logic.set_topup_wait(state, turret_id, t, logic.TOPUP_WAIT_SECONDS)
        end
        log_event(t, "completed", string.format(
            "swap completed, box no longer loaded: %s (#%s) wanted %s",
            tostring(entry.turret_name), tostring(turret_id), tostring(entry.wanted)
        ))
        if is_send_job then
            fill.record_send_trip_failure(turret_id, t)
        end
    elseif outcome == "externally_satisfied" then
        local reorder_res = nil
        if entry.is_refill == true and entry.loader_item ~= nil and entry.loader_item.Removed ~= true then
            reorder_res = reorder.loader(
                entry.loader_item, get_component(entry.loader_item, "ItemContainer"),
                entry.wanted, entry.bot, t, turret_id
            )
        end
        local satisfied_reason = entry.is_refill == true
            and reorder_res ~= "reordered" and reorder_res ~= "already_first"
            and "loader already satisfied, not yet the next shot"
            or "loader already satisfied"
        release_pending_swap(turret_id, t, satisfied_reason, false, false)
        fill.reset_target_watch(turret_id)
        if is_send_job then
            fill.send_jobs[turret_id].consecutive_failures = 0
        end
    elseif outcome == "player_took_over" then
        release_pending_swap(turret_id, t, "player took over", false, false)
        fill.reset_target_watch(turret_id)
        if is_send_job then
            fill.end_send_job(turret_id, t, "player took over", false)
        end
    elseif outcome == "interrupted" then
        local new_parent = entry.via == "gunner" and bot_alive and find_new_parent(entry, turret_id) or nil
        local reason = "interrupted"
        if new_parent ~= nil then
            local carried, why = carry_over_swap(entry, turret_id, new_parent, t)
            if carried then
                return "pending"
            end
            reason = "new order, " .. why
        end
        release_pending_swap(turret_id, t, reason, false, false)
        fill.reset_target_watch(turret_id)
        if is_send_job then
            fill.end_send_job(turret_id, t, bot_alive and "trip interrupted" or "bot dead or removed", false)
        end
    elseif outcome == "abandoned" then
        release_pending_swap(turret_id, t, "objective abandoned", not is_top_up, true)
        fill.reset_target_watch(turret_id)
        if is_top_up then
            logic.set_topup_wait(state, turret_id, t, logic.TOPUP_WAIT_SECONDS)
        end
        if logic.is_nuclear_name(entry.wanted) or has_item_tag(entry.box, "nuclearexplosive") then
            if not is_top_up then
                state.nuclear_failures[turret_id] = entry.wanted
            end
            -- Last, so the panel's footer shows this line and not the back-off.
            log_event(t, "nuclear", logic.NUCLEAR_HINT)
        end
        if is_send_job then
            fill.record_send_trip_failure(turret_id, t)
        end
    elseif outcome == "timeout" then
        release_pending_swap(turret_id, t, string.format("timeout %d s", logic.SWAP_TIMEOUT), not is_top_up, true)
        fill.reset_target_watch(turret_id)
        if is_top_up then
            logic.set_topup_wait(state, turret_id, t, logic.TOPUP_WAIT_SECONDS)
        end
        if is_send_job then
            fill.record_send_trip_failure(turret_id, t)
        end
    end
    return outcome
end

local function poll_all_pending(t)
    local ids = {}
    local count = 0
    for turret_id in pairs(state.pending) do
        count = count + 1
        ids[count] = turret_id
    end
    for i = 1, count do
        poll_turret_pending(ids[i], t)
    end
end

-- Ends the trips of characters a player has just taken over, before anything else is done for those trips.
function fill.end_player_trips(t)
    local swap_ids, store_ids = nil, nil
    for turret_id, entry in pairs(state.pending) do
        if fill.is_player_controlled(entry.bot) then
            swap_ids = swap_ids or {}
            swap_ids[#swap_ids + 1] = turret_id
        end
    end
    for turret_id, active in pairs(fill.active_store) do
        if fill.is_player_controlled(active.bot) then
            store_ids = store_ids or {}
            store_ids[#store_ids + 1] = turret_id
        end
    end
    for i = 1, swap_ids ~= nil and #swap_ids or 0 do
        poll_turret_pending(swap_ids[i], t)
    end
    for i = 1, store_ids ~= nil and #store_ids or 0 do
        fill.poll_store(store_ids[i], t)
    end
end

local function get_real_clock()
    if TurretAmmoOrders ~= nil and type(TurretAmmoOrders.clock) == "function" then
        return TurretAmmoOrders.clock()
    end
    return os.clock()
end

local function get_wall_clock()
    if Timer ~= nil and Timer.GetTime ~= nil then
        local ok, t = pcall(Timer.GetTime)
        if ok and type(t) == "number" then
            return t
        end
    end
    return get_real_clock()
end

local function read_real_clock_safe()
    local ok, t = pcall(get_real_clock)
    if ok and type(t) == "number" then
        return t
    end
    return nil
end

-- L6: log calls of 15 ms or more, rate-limited per name; allocate no table or string below the limit.
local function finish_slow_check(name, start_real)
    if start_real == nil then
        return
    end
    local end_real = read_real_clock_safe()
    if end_real == nil then
        return
    end
    local elapsed = end_real - start_real
    if elapsed < SLOW_CALL_THRESHOLD then
        return
    end
    local ok_w, wall_now = pcall(get_wall_clock)
    local rate_t = (ok_w and type(wall_now) == "number") and wall_now or end_real
    if logic.is_report_due(slow_times, name, rate_t, logic.ERROR_INTERVAL) then
        log_line(string.format("slow %s: %.1f ms", name, elapsed * 1000))
    end
end

-- L1: after a core scan error, fall back to direct search for 30 s; clock going backwards ends the window.
local function is_core_scan_in_fallback(wall_now)
    if core_scan_failed_at == nil then
        return false
    end
    if wall_now < core_scan_failed_at or (wall_now - core_scan_failed_at) >= CORE_SCAN_FALLBACK_SECONDS then
        core_scan_failed_at = nil
        return false
    end
    return true
end

-- S2: how many usable shells a loader holds. The game counts them over the loader's slots on each call (six at most),
-- so it is one cheap call.
local function read_shell_count(container)
    return container.ContainedNonBrokenItemCount
end

-- S2: the usable shells of a loader by the game's own count, or nil when it cannot be read (reported, at most once per
-- ERROR_INTERVAL).
local function read_usable_count(container)
    local ok, count = pcall(read_shell_count, container)
    if ok and type(count) == "number" then
        return count
    end
    report_error("shell count", ok and "not a number" or count, false)
    return nil
end

-- S2: the loader to watch after a check: the refill loader of the decision while it holds a usable shell right now
-- (read live, since the decision may be up to 5 s old), else nil. The second value is true when the count could not
-- be read: nothing is watched then, and the caller drops the decision, so each of the 4 checks a second looks at the
-- loader itself.
local function get_loader_to_watch(container)
    if container == nil then
        return nil, false
    end
    local count = read_usable_count(container)
    if count == nil then
        return nil, true
    end
    return count > 0 and container or nil, false
end

-- S3: is the published count of the boxes aboard missing, dated in the future (the clock went back), or older than
-- max_age?
local function is_pool_older_than(pub, wall_now, max_age)
    return pub == nil or type(pub.completed_at) ~= "number" or wall_now < pub.completed_at
        or (wall_now - pub.completed_at) > max_age
end

-- S3: while a loader the mod acts on still holds usable ammo, asks for a new count of the boxes aboard once the last
-- one is WATCHED_POOL_REFRESH_AGE old, so a recent one is there when the loader runs dry. Main sub only, like the scan.
local function keep_watched_pool_fresh(turret_item)
    local main_sub = get_main_sub()
    local main_sub_id = read_entity_id(main_sub)
    local turret_sub = turret_item.Submarine
    if main_sub == nil or main_sub_id == nil or turret_sub == nil or not is_same_submarine(turret_sub, main_sub) then
        return
    end
    local wall_now = get_wall_clock()
    if is_core_scan_in_fallback(wall_now) then
        return
    end
    if is_pool_older_than(scan.get_published(panel_scan, main_sub_id), wall_now, WATCHED_POOL_REFRESH_AGE) then
        gunner_scan_requested = true
        scan.request_pass(panel_scan)
    end
end

function fill.make_store_ready_decision(wanted, loader_item, loader_container, load_mode, watch_container)
    return {
        needs = false,
        reason = "store_ready",
        store_ready = true,
        wanted = wanted,
        loader_item = loader_item,
        loader_container = loader_container,
        is_refill = loader_item ~= nil,
        load_mode = load_mode,
        watch_container = watch_container,
    }
end

function fill.make_top_up_deferred_decision(wanted, loader_item, loader_container, load_mode, watch_container)
    return {
        needs = false,
        reason = "top_up_deferred",
        wanted = wanted,
        loader_item = loader_item,
        loader_container = loader_container,
        is_refill = true,
        load_mode = load_mode,
        watch_container = watch_container,
    }
end

function fill.maybe_preempt_store_for_first_trip(turret_id, t, force_check)
    local active = fill.active_store[turret_id]
    if active == nil or active.via == "leftover"
        or state.pending[turret_id] ~= nil or not is_bot_alive(active.bot) then
        return false
    end
    local turret_item = active.turret_item
    if turret_item == nil or is_entity_removed(turret_item) then
        return false
    end
    local send_job = active.via == "send" and fill.send_jobs[turret_id] or nil
    if active.via == "send" and send_job == nil then
        return false
    end
    if not force_check and active.last_preempt_check ~= nil and t >= active.last_preempt_check
        and (t - active.last_preempt_check) < GUNNER_CHECK_INTERVAL then
        return false
    end
    active.last_preempt_check = t
    local wanted = send_job ~= nil and send_job.wanted or get_wanted_ammo(turret_item)
    if wanted == nil then
        return false
    end
    if active.via == "gunner" and logic.is_backed_off(state, turret_id, t) then
        return false
    end
    if send_job ~= nil and has_foreign_top_level_move_item(send_job.obj_mgr) then
        return false
    end
    local loader_item, loader_container = find_loader(turret_item, active.bot)
    if loader_item == nil or loader_container == nil
        or get_loader_mode(loader_item, loader_container) ~= logic.LOADER_REFILL then
        return false
    end
    local contained = read_contained_descriptors(loader_item)
    if logic.has_wanted_loaded(wanted, contained) then
        return false
    end
    if not force_check and active.last_preempt_spare_check ~= nil and t >= active.last_preempt_spare_check
        and (t - active.last_preempt_spare_check) < fill.PREEMPT_SPARE_INTERVAL then
        return false
    end
    active.last_preempt_spare_check = t
    local pool, loader_ids = nil, nil
    local main_sub = get_main_sub()
    local main_sub_id = read_entity_id(main_sub)
    local turret_sub = turret_item.Submarine
    if main_sub ~= nil and main_sub_id ~= nil and turret_sub ~= nil and is_same_submarine(turret_sub, main_sub) then
        local wall_now = get_wall_clock()
        if not is_core_scan_in_fallback(wall_now) then
            local pub = scan.get_published(panel_scan, main_sub_id)
            if is_pool_older_than(pub, wall_now, WATCHED_POOL_MAX_AGE) then
                gunner_scan_requested = true
                scan.request_pass(panel_scan)
                return false
            end
            pool = (pub.boxes_by_id ~= nil and pub.boxes_by_id[wanted]) or {}
            local tc = scan.get_turret_cache(panel_scan, main_sub_id)
            loader_ids = (tc ~= nil and tc.loader_ids) or pub.loader_ids or {}
        end
    end
    local box = find_candidate_box(
        turret_item, loader_item, loader_container, wanted, active.bot, pool, loader_ids, t
    )
    if box == nil then
        return false
    end
    fill.release_store(turret_id, false)
    logic.invalidate_cache(state, turret_id)
    return true
end

function fill.preempt_all_stores_for_first_trip(t)
    local ids = {}
    local count = 0
    for turret_id in pairs(fill.active_store) do
        count = count + 1
        ids[count] = turret_id
    end
    for i = 1, count do
        fill.maybe_preempt_store_for_first_trip(ids[i], t, false)
    end
end

local function evaluate_turret(turret_item, character, t, turret_comp, sub_empty, topup_waiting)
    local turret_id = turret_item.ID
    local bot_id = character.ID
    local cached = logic.get_cached_decision(state, turret_id, bot_id, t)
    if cached ~= nil then
        if cached.is_refill and cached.watch_container ~= nil and cached.wanted ~= nil
            and cached.loader_item ~= nil then
            local is_fill_cached = cached.load_mode == logic.LOAD_MODE_FILL
            local r_status, wanted_count, cap = reorder.loader(
                cached.loader_item, cached.watch_container, cached.wanted, character, t, turret_id, is_fill_cached
            )
            if cached.reason == "already_loaded" then
                if r_status == "no_pick" or r_status == "none" then
                    logic.invalidate_cache(state, turret_id, bot_id)
                    cached = nil
                elseif is_fill_cached and type(wanted_count) == "number" and type(cap) == "number"
                    and wanted_count < cap then
                    logic.invalidate_cache(state, turret_id, bot_id)
                    cached = nil
                end
            elseif cached.reason == "top_up_deferred" then
                if r_status == "no_pick" or r_status == "none"
                    or (type(wanted_count) == "number" and type(cap) == "number" and wanted_count >= cap) then
                    logic.invalidate_cache(state, turret_id, bot_id)
                    cached = nil
                else
                    keep_watched_pool_fresh(turret_item)
                    local target_clear = sub_empty and fill.observe_target(turret_id, turret_comp, bot_id, t) or false
                    if target_clear and not topup_waiting then
                        logic.invalidate_cache(state, turret_id, bot_id)
                        cached = nil
                    end
                end
            elseif cached.is_top_up == true then
                if r_status == "no_pick" or r_status == "none"
                    or (type(wanted_count) == "number" and type(cap) == "number" and wanted_count >= cap) then
                    logic.invalidate_cache(state, turret_id, bot_id)
                    cached = nil
                else
                    keep_watched_pool_fresh(turret_item)
                    local target_clear = sub_empty and fill.observe_target(turret_id, turret_comp, bot_id, t) or false
                    if target_clear and not topup_waiting and fill.has_pending_store(turret_id, t) then
                        return fill.make_store_ready_decision(
                            cached.wanted, cached.loader_item, cached.loader_container,
                            cached.load_mode, cached.watch_container
                        )
                    end
                    if cached.needs and (not target_clear or topup_waiting) then
                        return fill.make_top_up_deferred_decision(
                            cached.wanted, cached.loader_item, cached.loader_container,
                            cached.load_mode, cached.watch_container
                        )
                    end
                end
            elseif cached.reason ~= "already_loaded"
                and (r_status == "reordered" or r_status == "already_first") then
                logic.invalidate_cache(state, turret_id, bot_id)
                cached = nil
            end
        end
        if cached ~= nil and not cached.needs and cached.reason ~= "top_up_deferred"
            and fill.has_pending_store(turret_id, t) then
            if cached.is_refill then
                keep_watched_pool_fresh(turret_item)
            end
            if sub_empty and fill.observe_target(turret_id, turret_comp, bot_id, t) and not topup_waiting then
                return fill.make_store_ready_decision(
                    cached.wanted, cached.loader_item, cached.loader_container,
                    cached.load_mode, cached.watch_container
                )
            end
        end
    end
    if cached ~= nil then
        if cached.needs then
            local box = cached.box
            if box == nil or box.Removed == true or type(box.Condition) ~= "number"
                or box.Condition <= 0
                or is_in_turret_loader(box, cached.loader_ids)
                or is_ignored_by_ai(box, character)
                or is_in_other_living_character_inventory(box, character)
                or logic.is_box_reserved(state, box.ID, turret_id)
                or logic.is_box_excluded(state, turret_id, box.ID, t) then
                logic.invalidate_cache(state, turret_id, bot_id)
                cached = nil
            end
        end
    end
    if cached ~= nil then
        return cached
    end
    local turret_tags = get_instance_tags(turret_item)
    local wanted = logic.get_wanted_from_tags(turret_tags)
    if wanted == nil then
        reorder.remember(turret_item, nil, nil)
        if fill.has_pending_store(turret_id, t) and sub_empty
            and fill.observe_target(turret_id, turret_comp, bot_id, t) and not topup_waiting then
            return fill.make_store_ready_decision(nil, nil, nil, nil, nil)
        end
        local decision = { needs = false, reason = "no_want" }
        logic.set_cached_decision(state, turret_id, bot_id, t, decision)
        return decision
    end
    local loader_item, loader_container = find_loader(turret_item, character)
    if loader_item == nil or loader_container == nil then
        if fill.has_pending_store(turret_id, t) and sub_empty
            and fill.observe_target(turret_id, turret_comp, bot_id, t) and not topup_waiting then
            return fill.make_store_ready_decision(wanted, nil, nil, nil, nil)
        end
        local decision = { needs = false, reason = "no_loader", wanted = wanted }
        logic.set_cached_decision(state, turret_id, bot_id, t, decision)
        return decision
    end
    local loader_mode = get_loader_mode(loader_item, loader_container)
    reorder.remember(turret_item, wanted, loader_mode)
    local is_refill = loader_mode == logic.LOADER_REFILL
    local load_mode = is_refill and logic.get_load_mode_from_tags(turret_tags) or nil
    local is_fill = is_refill and load_mode == logic.LOAD_MODE_FILL
    local is_acted_on = logic.is_loader_mode_acted_on(loader_mode)
    local watch_container = is_acted_on and loader_container or nil
    local reorder_status, wanted_count, cap = nil, nil, nil
    if is_refill then
        reorder_status, wanted_count, cap = reorder.loader(
            loader_item, loader_container, wanted, character, t, turret_id, is_fill
        )
    end
    local contained = nil
    local mismatched, reason
    if is_refill and reorder_status ~= "no_pick" and reorder_status ~= "none" and reorder_status ~= "skip" then
        if reorder_status == "failed" then
            mismatched = false
            reason = "reorder_failed"
        elseif not is_fill then
            mismatched = false
            reason = "already_loaded"
        elseif type(cap) == "number" and type(wanted_count) == "number" and wanted_count >= cap then
            mismatched = false
            reason = "already_loaded"
        else
            keep_watched_pool_fresh(turret_item)
            local target_clear = sub_empty and fill.observe_target(turret_id, turret_comp, bot_id, t) or false
            if not target_clear or topup_waiting then
                local decision = fill.make_top_up_deferred_decision(
                    wanted, loader_item, loader_container, load_mode, watch_container
                )
                logic.set_cached_decision(state, turret_id, bot_id, t, decision)
                return decision
            end
            if fill.has_pending_store(turret_id, t) then
                return fill.make_store_ready_decision(
                    wanted, loader_item, loader_container, load_mode, watch_container
                )
            end
            mismatched = true
            reason = "top_up"
        end
    else
        contained = read_contained_descriptors(loader_item)
        mismatched, reason = logic.is_loader_mismatched(
            wanted, loader_container.Capacity, contained, loader_mode, load_mode
        )
        if mismatched and reason == "top_up" then
            keep_watched_pool_fresh(turret_item)
            local target_clear = sub_empty and fill.observe_target(turret_id, turret_comp, bot_id, t) or false
            if not target_clear or topup_waiting then
                local decision = fill.make_top_up_deferred_decision(
                    wanted, loader_item, loader_container, load_mode, watch_container
                )
                logic.set_cached_decision(state, turret_id, bot_id, t, decision)
                return decision
            end
            if fill.has_pending_store(turret_id, t) then
                return fill.make_store_ready_decision(
                    wanted, loader_item, loader_container, load_mode, watch_container
                )
            end
        end
    end
    if not mismatched then
        if reason == "already_loaded" then
            keep_watched_pool_fresh(turret_item)
        end
        if fill.has_pending_store(turret_id, t) and sub_empty
            and fill.observe_target(turret_id, turret_comp, bot_id, t) and not topup_waiting then
            return fill.make_store_ready_decision(
                wanted, loader_item, loader_container, load_mode, watch_container
            )
        end
        local decision = {
            needs = false,
            reason = reason,
            wanted = wanted,
            loader_item = loader_item,
            loader_container = loader_container,
            is_refill = is_refill,
            load_mode = load_mode,
            watch_container = watch_container,
        }
        logic.set_cached_decision(state, turret_id, bot_id, t, decision)
        return decision
    end
    local is_top_up = reason == "top_up"
    if contained == nil then
        contained = read_contained_descriptors(loader_item)
    end
    local pool, loader_ids, pub_used = nil, nil, nil
    -- A railgun loader, or a single-slot loader that ran dry, uses the watched published pool.
    local is_urgent = is_refill or logic.first_usable_item(contained) == nil
    local main_sub = get_main_sub()
    local main_sub_id = read_entity_id(main_sub)
    local turret_sub = turret_item.Submarine
    if main_sub ~= nil and main_sub_id ~= nil and turret_sub ~= nil and is_same_submarine(turret_sub, main_sub) then
        local wall_now = get_wall_clock()
        if not is_core_scan_in_fallback(wall_now) then
            local max_age = is_urgent and WATCHED_POOL_MAX_AGE or GUNNER_SCAN_MAX_AGE
            local pub = scan.get_published(panel_scan, main_sub_id)
            if is_pool_older_than(pub, wall_now, max_age) then
                gunner_scan_requested = true
                scan.request_pass(panel_scan)
                return {
                    needs = false,
                    reason = "searching",
                    is_refill = is_refill,
                    load_mode = load_mode,
                    watch_container = watch_container,
                }
            end
            if is_pool_older_than(pub, wall_now, WATCHED_POOL_REFRESH_AGE) then
                gunner_scan_requested = true
                scan.request_pass(panel_scan)
            end
            pub_used = pub
            pool = (pub.boxes_by_id ~= nil and pub.boxes_by_id[wanted]) or {}
            local tc = scan.get_turret_cache(panel_scan, main_sub_id)
            loader_ids = (tc ~= nil and tc.loader_ids) or pub.loader_ids or {}
        end
    end
    local box, used_loader_ids = find_candidate_box(
        turret_item, loader_item, loader_container, wanted, character, pool, loader_ids, t
    )
    if box == nil and pub_used ~= nil and (is_top_up or (is_urgent and not is_refill))
        and is_pool_older_than(pub_used, get_wall_clock(), GUNNER_SCAN_MAX_AGE) then
        -- Found nothing in an old count: ask for a fresh one.
        gunner_scan_requested = true
        scan.request_pass(panel_scan)
    end
    local needed, swap_reason = logic.is_swap_needed(
        wanted, loader_container.Capacity, contained, box, loader_mode, load_mode
    )
    local decision = {
        needs = needed,
        reason = swap_reason,
        wanted = wanted,
        box = box,
        loader_item = loader_item,
        loader_container = loader_container,
        loader_ids = used_loader_ids,
        is_refill = is_refill,
        load_mode = load_mode,
        is_top_up = is_top_up,
        watch_container = watch_container,
    }
    logic.set_cached_decision(state, turret_id, bot_id, t, decision)
    if not needed and fill.has_pending_store(turret_id, t) and sub_empty
        and fill.observe_target(turret_id, turret_comp, bot_id, t) and not topup_waiting then
        return fill.make_store_ready_decision(
            wanted, loader_item, loader_container, load_mode, watch_container
        )
    end
    return decision
end

local function speak_out_of_ammo(character, turret_item, old_name, new_name, t)
    local template = nil
    if TextManager ~= nil then
        local ok, text = pcall(function() return TextManager.Get(CALLOUT_KEY).Value end)
        if ok and type(text) == "string" and string.find(text, "[old]", 1, true) ~= nil then
            template = text
        end
    end
    character:Speak(
        logic.callout_text(template or CALLOUT_FALLBACK, old_name, new_name),
        nil, 0, CALLOUT_SPEECH_ID, CALLOUT_MIN_DURATION
    )
    log_event(t, "callout", string.format(
        "out of %s: %s now uses %s", old_name, item_display_name(turret_item), new_name
    ))
end

-- O1: the gunner says so when its turret went over to another ammo type because no box of the old type is left.
-- Main sub only, because the count comes from the shared scan; the scan must have started after the change, or a
-- box just taken out of the loader would be missing from it.
local function check_ammo_callout(character, turret_item)
    local turret_id = turret_item.ID
    local t = now()
    -- At most one look per turret and CALLOUT_INTERVAL, also when the look ends early.
    if not logic.is_report_due(callout_checks, turret_id, t, logic.CALLOUT_INTERVAL) then
        return
    end
    local main_sub = get_main_sub()
    if main_sub == nil or not is_same_submarine(turret_item.Submarine, main_sub) then
        return
    end
    local loader_item = find_loader(turret_item, character)
    if loader_item == nil then
        return
    end
    local wall_now = get_wall_clock()
    local rec = logic.observe_loaded_ammo(
        callout_memory, loader_item.ID, read_contained_descriptors(loader_item), t, wall_now
    )
    if rec == nil then
        return
    end
    local pub = scan.get_published(panel_scan, read_entity_id(main_sub))
    if pub ~= nil and type(pub.started_at) == "number" and pub.started_at >= rec.change.wall then
        local boxes = pub.boxes_by_id[rec.id]
        local old_name, new_name = rec.name or rec.id, rec.change.name or rec.change.id
        logic.finish_ammo_change(rec)
        if boxes == nil or #boxes == 0 then
            speak_out_of_ammo(character, turret_item, old_name, new_name, t)
        end
    elseif t - rec.change.at > logic.CALLOUT_WAIT_SECONDS then
        log_event(t, "callout", string.format(
            "callout skipped on %s: no fresh box count (%s -> %s)",
            item_display_name(turret_item), rec.name or rec.id, rec.change.name or rec.change.id
        ))
        logic.finish_ammo_change(rec)
    elseif not is_core_scan_in_fallback(wall_now) then
        -- L1: a scan that just failed is not asked for again until its 30 s are over.
        gunner_scan_requested = true
        scan.request_pass(panel_scan)
    end
end

-- N5: the bot works a turret under another operate objective than its swap hangs on, so the old one is dead. This
-- catches what the poll has not seen yet or cannot judge. Returns true when the swap goes on under this objective.
local function follow_new_order(character, objective, turret_id, t)
    for pending_id, entry in pairs(state.pending) do
        if entry.via == "gunner" and entry.bot_id == character.ID and entry.parent_objective ~= objective then
            -- A swap that just finished is logged as such; only one still open goes on or is cut off.
            if poll_turret_pending(pending_id, t) ~= "pending" then
                return false
            end
            if entry.parent_objective == objective then
                return true
            end
            local carried, why = false, "another gun"
            if pending_id == turret_id then
                carried, why = carry_over_swap(entry, turret_id, objective, t)
            end
            if carried then
                return true
            end
            release_pending_swap(pending_id, t, "new order, " .. why, false, false)
            return false
        end
    end
    for store_id, active in pairs(fill.active_store) do
        if active.via == "gunner" and active.bot_id == character.ID and active.parent_objective ~= objective then
            if fill.poll_store(store_id, t) ~= "pending" then
                return false
            end
            if active.parent_objective == objective then
                return true
            end
            if store_id == turret_id and fill.carry_over_store(active, objective) then
                return true
            end
            fill.release_store(store_id)
            return false
        end
    end
    return false
end

-- Has the bot's move into an acted-on loader ended, with the ammo put in (completed) or without (abandoned: the box
-- was gone, unreachable, ...)? The bot is back at the gun then and may fire the ammo that got in, and the loader has
-- to be watched again before that (the game reloads in the frame the loader runs dry), so an ended swap is settled
-- straight away in either the gun's next CrewAIOperate call (is_gunner_check_due / before_crew_ai_operate_body) or the
-- next think (on_think_body), rather than waiting for the 1 s poll.
local function has_ended_swap(turret_id)
    local entry = state.pending[turret_id]
    if entry == nil then
        return false
    end
    local completed, abandoned = read_objective_flags(entry.objective)
    return completed or abandoned
end

-- Behaviour 5: Before Turret.CrewAIOperate.
local function before_crew_ai_operate_body(instance, ptable)
    if disabled_for_round or not is_ai_side() then
        return
    end
    if instance == nil or instance.Item == nil or ptable == nil then
        return
    end
    local character = ptable["character"]
    local objective = ptable["objective"]
    if character == nil or objective == nil then
        return
    end
    if character.IsBot ~= true or character.IsOnPlayerTeam ~= true then
        return
    end
    local turret_item = instance.Item
    local turret_id = turret_item.ID
    -- A failing callout is logged and never stops a swap.
    local ok_callout, callout_err = pcall(check_ammo_callout, character, turret_item)
    if not ok_callout then
        report_error("callout", callout_err, false)
    end
    local t = now()
    if fill.send_jobs[turret_id] ~= nil then
        fill.end_send_job(turret_id, t, "gunner took over", false)
    end
    fill.leftover_idle_since[turret_id] = nil
    if fill.has_ended_store(turret_id) then
        fill.poll_store(turret_id, t)
    end
    if fill.active_store[turret_id] ~= nil and fill.active_store[turret_id].via == "leftover" then
        fill.release_store(turret_id, false)
    end
    if follow_new_order(character, objective, turret_id, t) then
        -- Skip vanilla CrewAIOperate for this tick so the swap runs next.
        ptable.PreventExecution = true
        return false
    end
    if has_ended_swap(turret_id) then
        poll_turret_pending(turret_id, t)
    end
    if fill.has_ended_store(turret_id) then
        fill.poll_store(turret_id, t)
    end
    if not logic.has_pending_swap(state, turret_id) and fill.active_store[turret_id] ~= nil then
        fill.maybe_preempt_store_for_first_trip(turret_id, t, false)
    end
    if logic.has_pending_swap(state, turret_id) or fill.active_store[turret_id] ~= nil then
        -- Reorder still runs while a swap or store trip is pending (e.g. a pick shell arrived in another slot).
        local pending = state.pending[turret_id]
        if pending ~= nil and pending.is_refill == true and pending.loader_item ~= nil then
            reorder.loader(
                pending.loader_item, get_component(pending.loader_item, "ItemContainer"),
                pending.wanted, character, t, turret_id
            )
        elseif fill.active_store[turret_id] ~= nil then
            local wanted = get_wanted_ammo(turret_item)
            if wanted ~= nil then
                local l_item, l_cont = find_loader(turret_item, character)
                if l_item ~= nil and l_cont ~= nil then
                    reorder.loader(l_item, l_cont, wanted, character, t, turret_id)
                end
            end
        end
        return
    end
    if logic.is_backed_off(state, turret_id, t) then
        -- Reorder still runs while backed off.
        local wanted = get_wanted_ammo(turret_item)
        if wanted ~= nil then
            local l_item, l_cont = find_loader(turret_item, character)
            if l_item ~= nil and l_cont ~= nil then
                local l_mode = get_loader_mode(l_item, l_cont)
                reorder.remember(turret_item, wanted, l_mode)
                reorder.loader(l_item, l_cont, wanted, character, t, turret_id)
            end
        else
            reorder.remember(turret_item, nil, nil)
        end
        return
    end
    local sub_empty = is_collection_empty(objective.SubObjectives)
    local topup_waiting = logic.is_topup_waiting(state, turret_id, t)
    local decision = evaluate_turret(turret_item, character, t, instance, sub_empty, topup_waiting)
    -- An acted-on loader that holds usable ammo is watched so the check runs in the exact frame it runs dry,
    -- before vanilla adds its own reload.
    local checks = gunner_checks[turret_id]
    if checks ~= nil then
        checks.recheck = nil
        local is_unreadable
        checks.watch, is_unreadable = get_loader_to_watch(decision.watch_container)
        if is_unreadable then
            logic.invalidate_cache(state, turret_id)
        end
    end
    if decision.store_ready == true then
        local store_entry, target_container, target_container_item, store_pos = fill.pop_next_store_item(
            turret_id, turret_item, character, t
        )
        if store_entry ~= nil then
            local started = fill.start_store_trip(
                turret_id, turret_item, character, "gunner", objective, objective.objectiveManager,
                store_entry, target_container, target_container_item, t, store_pos
            )
            if started then
                -- Skip vanilla CrewAIOperate for this tick so the store sub-objective runs next.
                ptable.PreventExecution = true
                return false
            end
        end
        logic.invalidate_cache(state, turret_id, character.ID)
        decision = evaluate_turret(turret_item, character, t, instance, sub_empty, topup_waiting)
        if checks ~= nil then
            local is_unreadable
            checks.watch, is_unreadable = get_loader_to_watch(decision.watch_container)
            if is_unreadable then
                logic.invalidate_cache(state, turret_id)
            end
        end
    end
    if not decision.needs then
        return
    end
    -- Do not start a fetch when the operate objective already has a sub-objective.
    if not sub_empty then
        return
    end
    local is_top_up = decision.is_top_up == true
    local loader_item = decision.loader_item
    local loader_container = decision.loader_container
    if loader_item == nil or loader_container == nil then
        loader_item, loader_container = find_loader(turret_item, character)
        if loader_item == nil or loader_container == nil then
            return
        end
    end
    local contained = read_contained_descriptors(loader_item)
    local is_refill = decision.is_refill == true
    if is_refill then
        local is_fill = decision.load_mode == logic.LOAD_MODE_FILL
        local r_status, wanted_count, cap = reorder.loader(
            loader_item, loader_container, decision.wanted, character, t, turret_id, is_fill
        )
        if is_top_up then
            if r_status == "failed" then
                logic.invalidate_cache(state, turret_id)
                return
            end
            if r_status == "no_pick" or r_status == "none" then
                -- Loader lost its last choice shell right now: switch to a first trip.
                is_top_up = false
            elseif r_status == "skip" then
                local u_cnt = logic.count_usable_wanted(decision.wanted, contained)
                if u_cnt == 0 then
                    is_top_up = false
                elseif type(loader_container.Capacity) == "number" and u_cnt >= loader_container.Capacity then
                    logic.invalidate_cache(state, turret_id)
                    return
                end
            elseif type(cap) == "number" and type(wanted_count) == "number" and wanted_count >= cap then
                logic.invalidate_cache(state, turret_id)
                return
            end
        else
            if r_status == "skip" then
                if logic.has_wanted_loaded(decision.wanted, contained) then
                    logic.invalidate_cache(state, turret_id)
                    return
                end
            elseif r_status ~= "no_pick" and r_status ~= "none" then
                logic.invalidate_cache(state, turret_id)
                return
            end
        end
    end
    local is_fill_mode = is_refill and decision.load_mode == logic.LOAD_MODE_FILL
    local source_container_item = is_fill_mode
        and fill.get_source_container(decision.box, decision.loader_ids) or nil
    local before_items = (is_fill_mode and not is_top_up)
        and fill.snapshot_loader_items(loader_item, decision.wanted) or nil
    local store_removed = not is_top_up and logic.should_store_removed(is_refill, contained)
    local remove_existing = not is_top_up
    local ok_obj, move_obj = pcall(
        new_move_item_objective,
        character, decision.box, objective.objectiveManager, loader_container,
        store_removed, nil, remove_existing
    )
    if not ok_obj then
        logic.invalidate_cache(state, turret_id)
        if is_top_up then
            logic.set_topup_wait(state, turret_id, t, logic.TOPUP_WAIT_SECONDS)
        else
            logic.set_backoff(state, turret_id, t, logic.BACKOFF_SECONDS)
        end
        if logic.is_report_due(error_times, "construct:" .. tostring(turret_id), t, logic.ERROR_INTERVAL) then
            log_event(t, "error", string.format(
                "could not build swap objective for %s (#%s): %s; backing off %d s",
                item_display_name(turret_item), tostring(turret_id), tostring(move_obj), logic.BACKOFF_SECONDS
            ))
        end
        return
    end
    objective.AddSubObjective(move_obj)
    begin_swap(
        turret_item, loader_item, decision.wanted, character, decision.box,
        "gunner", move_obj, objective, nil, t, {
            is_top_up = is_top_up,
            source_container_item = source_container_item,
            before_items = before_items,
        }
    )
    -- Skip vanilla CrewAIOperate for this tick so the added ammo-swap sub-objective runs next.
    ptable.PreventExecution = true
    return false
end

-- S2: has the watched loader just run dry? Called on every call for a gun, between its checks and on the frame of one,
-- and only while its loader holds shells: it clears watch the moment the count reads 0, so a loader that stays empty
-- (a bot is on its way with a shell, or none is aboard) costs one extra check and no more, until a later check finds
-- shells again.
local function has_watched_loader_run_dry(last, turret_id)
    local count = read_usable_count(last.watch)
    if count == nil then
        last.watch = nil
        logic.invalidate_cache(state, turret_id)
        return false
    end
    if count > 0 then
        return false
    end
    last.watch = nil
    return true
end

-- The game calls CrewAIOperate every frame for every gunner, and each full check leaves about 35 KB for the garbage
-- collector. So a gun is checked 4 times a second, and at once when it is worked under another objective (N5), gets
-- another ammo choice (api_set), or (S2) its watched loader runs dry: the game reloads in the frame it sees that, with
-- its own choice, so the check has to come first. The same goes for a swap that has ended: its move is over
-- (has_ended_swap) or something else settled or released it (clear_pending), so the swap is settled and the loader
-- watched again before the gun can empty what was just put in.
local function is_gunner_check_due(instance, ptable)
    local turret_item = instance ~= nil and instance.Item or nil
    if turret_item == nil or ptable == nil then
        return false
    end
    local turret_id, objective, wall = turret_item.ID, ptable["objective"], Timer.GetTime()
    local last = gunner_checks[turret_id]
    if last == nil then
        gunner_checks[turret_id] = { at = wall, objective = objective }
        return true
    end
    local due = last.recheck == true or last.objective ~= objective or wall < last.at
        or wall - last.at >= GUNNER_CHECK_INTERVAL
    -- A watched loader is read on every call, also on the frame of a scheduled check: the decision from the last look
    -- may still say the loader holds usable ammo, and it must not be used for a loader that has just run dry.
    if last.watch ~= nil and has_watched_loader_run_dry(last, turret_id) then
        logic.invalidate_cache(state, turret_id)
        due = true
    end
    if not due and (has_ended_swap(turret_id) or fill.has_ended_store(turret_id)) then
        due = true
    end
    if not due then
        return false
    end
    last.at, last.objective, last.recheck = wall, objective, nil
    return true
end

local function before_crew_ai_operate(instance, ptable)
    if not is_gunner_check_due(instance, ptable) then
        return
    end
    local start_real = read_real_clock_safe()
    local ret = before_crew_ai_operate_body(instance, ptable)
    finish_slow_check("gunner", start_real)
    if ret ~= nil then
        return ret
    end
end

local function on_think_body()
    -- Also after the mod switched itself off, which releases all swaps.
    if #late_releases > 0 then
        finish_late_releases()
    end
    if disabled_for_round or not is_ai_side() then
        return
    end
    local t = update_clock()
    if is_paused() then
        return
    end
    reorder.ask_for_first_scan()
    local did_scan_work = false
    if gunner_scan_requested and not panel_stepping then
        local frame = get_wall_clock()
        if panel_step_frame == frame then
            panel_step_frame = nil
        else
            core_step_frame = frame
            core_step_result = step_core_scan()
            did_scan_work = type(core_step_result) == "table" and core_step_result.did_work == true
        end
    end
    if next(state.pending) ~= nil or next(fill.active_store) ~= nil then
        fill.end_player_trips(t)
    end
    if next(state.pending) ~= nil then
        fill.drop_for_pending_topups(t)
    end
    if next(state.pending) ~= nil or next(fill.active_store) ~= nil then
        if last_poll_time < 0 or t < last_poll_time or (t - last_poll_time) >= logic.CACHE_TTL then
            last_poll_time = t
            poll_all_pending(t)
            fill.poll_all_stores(t)
        else
            -- Settle ended swaps/Sends/stores immediately so refill reorder puts the pick shell first,
            -- the dry-loader watch arms, and Send jobs start the next trip promptly.
            local ended_ids = nil
            for turret_id in pairs(state.pending) do
                if has_ended_swap(turret_id) then
                    if ended_ids == nil then
                        ended_ids = {}
                    end
                    ended_ids[#ended_ids + 1] = turret_id
                end
            end
            if ended_ids ~= nil then
                for i = 1, #ended_ids do
                    poll_turret_pending(ended_ids[i], t)
                end
            end
            local ended_stores = nil
            for turret_id in pairs(fill.active_store) do
                if fill.has_ended_store(turret_id) then
                    if ended_stores == nil then
                        ended_stores = {}
                    end
                    ended_stores[#ended_stores + 1] = turret_id
                end
            end
            if ended_stores ~= nil then
                for i = 1, #ended_stores do
                    fill.poll_store(ended_stores[i], t)
                end
            end
        end
    end
    if next(fill.active_store) ~= nil then
        fill.preempt_all_stores_for_first_trip(t)
    end
    if next(fill.send_jobs) ~= nil then
        fill.step_send_jobs(t)
    end
    if next(fill.store_queue) ~= nil then
        if fill.last_leftover_time < 0 or t < fill.last_leftover_time
            or (t - fill.last_leftover_time) >= fill.LEFTOVER_INTERVAL then
            fill.last_leftover_time = t
            fill.step_leftovers(t)
        end
    end
    if next(load_item.held_back) ~= nil then
        load_item.watch_held_back(t)
    end
    -- Once a second, reorder main-sub refill loaders known to have a pick (covers player-manned guns).
    -- Held back for at most one think when this think already did scan work, then runs on the next think.
    if next(reorder.known_turrets) ~= nil then
        if reorder.last_think_time < 0 or t < reorder.last_think_time
            or (t - reorder.last_think_time) >= reorder.THINK_INTERVAL then
            if did_scan_work and not reorder.deferred then
                reorder.deferred = true
            else
                reorder.deferred = false
                reorder.last_think_time = t
                reorder.known_turrets_pass(t)
            end
        else
            reorder.deferred = false
        end
    else
        reorder.deferred = false
    end
end

local function on_think()
    local start_real = read_real_clock_safe()
    on_think_body()
    finish_slow_check("think", start_real)
end

local function reset_runtime_state()
    state = logic.new_state()
    callout_memory = {}
    callout_checks = {}
    order_changes = {}
    late_releases = {}
    gunner_checks = {}
    reorder.waits = {}
    reorder.read_waits = {}
    reorder.known_turrets = {}
    reorder.last_think_time = -1
    reorder.deferred = false
    reorder.scanned_sub = nil
    load_item.reentrant = false
    load_item.clear_cache()
    load_item.held_back = {}
    load_item.held_back_count = 0
    load_item.search_cache = {}
    load_item.search_count = 0
    fill.target_watch = {}
    fill.store_queue = {}
    fill.put_away = {}
    fill.active_store = {}
    fill.send_jobs = {}
    fill.last_leftover_time = -1
    fill.leftover_idle_since = {}
    event_seq = 0
    scan.reset(panel_scan)
    gunner_scan_requested = false
    core_scan_failed_at = nil
    panel_stepping = false
    core_step_frame = nil
    core_step_result = nil
    panel_step_frame = nil
    error_times = {}
    slow_times = {}
    last_poll_time = -1
    mod_clock = 0
    last_wall_time = nil
end

local function on_round_end()
    local t = now()
    fill.end_all_send_jobs(t, "round end")
    fill.release_all_stores(true)
    fill.store_queue = {}
    release_all_pending(t, "round end")
    reset_runtime_state()
    if not registration_failed then
        disabled_for_round = false
    end
end

local function on_stop()
    local t = now()
    fill.end_all_send_jobs(t, "stop")
    fill.release_all_stores(true)
    fill.store_queue = {}
    release_all_pending(t, "stop")
    reset_runtime_state()
end

local function find_item_prefab(identifier)
    if ItemPrefab == nil or ItemPrefab.Prefabs == nil then
        return nil
    end
    local ok, prefab = pcall(function() return ItemPrefab.Prefabs[identifier] end)
    if ok and prefab ~= nil then
        return prefab
    end
    if Identifier ~= nil then
        local ok2, prefab2 = pcall(function() return ItemPrefab.Prefabs[Identifier(identifier)] end)
        if ok2 and prefab2 ~= nil then
            return prefab2
        end
    end
    return nil
end

local function prefab_display_name(identifier)
    if identifier == nil then
        return nil
    end
    local pname = read_prefab_name(find_item_prefab(identifier))
    if pname ~= nil then
        return pname
    end
    return identifier
end

local function collect_player_bots()
    local bots = {}
    local count = 0
    local char_list = Character ~= nil and Character.CharacterList or nil
    if char_list == nil then
        return bots
    end
    for _, ch in ipairs(to_list(char_list)) do
        if ch ~= nil and ch.Removed ~= true and ch.IsDead ~= true
            and ch.IsBot == true and ch.IsOnPlayerTeam == true then
            count = count + 1
            bots[count] = {
                id = ch.ID,
                name = tostring(ch.Name or ""),
                character = ch,
            }
        end
    end
    return bots
end

-- Q1: read Turret.User (Barotrauma 1.15.38.1, Turret.cs:67-81); log rate-limited and fall back to orders on error.
local function detect_turret_gunner(turret_item, turret_comp, bots)
    if turret_comp ~= nil then
        local ok_u, user = pcall(function() return turret_comp.User end)
        if not ok_u then
            report_error("Turret.User", user, false)
        elseif user ~= nil then
            local ok_dead, is_dead = pcall(function() return user.IsDead == true end)
            local ok_rem, is_rem = pcall(function() return user.Removed == true end)
            if (not ok_dead or not is_dead) and (not ok_rem or not is_rem) then
                local ok_bot, is_bot = pcall(function() return user.IsBot == true end)
                if ok_bot and is_bot then
                    local ok_name, name = pcall(function() return tostring(user.Name or "bot") end)
                    return { kind = "bot", name = ok_name and name or "bot" }
                end
                return { kind = "player" }
            end
        end
    end
    if type(bots) == "table" then
        for _, bot_entry in ipairs(bots) do
            local ch = bot_entry.character
            if ch ~= nil then
                local ok_orders, orders = pcall(function()
                    if ch.AIController ~= nil and ch.AIController.ObjectiveManager ~= nil
                        and ch.AIController.ObjectiveManager.CurrentOrders ~= nil then
                        return ch.AIController.ObjectiveManager.CurrentOrders
                    end
                    return ch.CurrentOrders
                end)
                if ok_orders and orders ~= nil then
                    for _, order in ipairs(to_list(orders)) do
                        if order ~= nil then
                            local ok_id, raw_id = pcall(function() return order.Identifier end)
                            local oid = ok_id and read_identifier_value(raw_id) or nil
                            if oid ~= nil and string.sub(oid, 1, 14) == "operateweapons" then
                                local ok_t, target = pcall(function()
                                    if order.TargetItemComponent ~= nil and order.TargetItemComponent.Item ~= nil then
                                        return order.TargetItemComponent.Item
                                    end
                                    return order.TargetEntity
                                end)
                                if ok_t and target ~= nil and is_same_entity(target, turret_item) then
                                    return { kind = "bot", name = bot_entry.name ~= "" and bot_entry.name or "bot" }
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    return { kind = "unmanned" }
end

local function is_turret_index(value)
    return type(value) == "number" and value >= 1 and value == math.floor(value)
end

local function resolve_turret(index)
    local sub = get_main_sub()
    if sub == nil then
        return nil, nil, nil, "no main submarine loaded"
    end
    local turrets, sub_items = collect_sub_turrets(sub)
    local turret_item = turrets[index]
    if turret_item == nil then
        return nil, nil, nil, "no turret at index " .. tostring(index) .. " (found " .. tostring(#turrets) .. ")"
    end
    return turret_item, turrets, sub_items, nil
end

local function build_turret_list_entry(
    index, turret_item, turret_comp, loader_item, loader_container, loader_name, capacity, aboard_info, bots, t
)
    local loaded_id, loaded_name, loaded_cond, loaded_cond_pct = nil, nil, nil, nil
    local contained = {}
    local aboard = {}
    local aboard_text = "none"
    if loader_item ~= nil and loader_container ~= nil then
        contained = read_contained_descriptors(loader_item)
        local shown = logic.first_usable_item(contained) or contained[1]
        if shown ~= nil then
            loaded_id = shown.identifier
            loaded_name = shown.name or prefab_display_name(loaded_id)
            loaded_cond = shown.condition
            loaded_cond_pct = shown.condition_pct
        end
        if aboard_info ~= nil then
            local a_count = 0
            for _, agg in ipairs(aboard_info.aboard) do
                a_count = a_count + 1
                aboard[a_count] = {
                    identifier = agg.identifier,
                    name = agg.name,
                    count = agg.count,
                }
            end
            aboard_text = aboard_info.aboard_text
        end
    end
    local wanted = get_wanted_ammo(turret_item)
    local loader_mode = get_loader_mode(loader_item, loader_container)
    local load_mode = loader_mode == logic.LOADER_REFILL and fill.get_mode(turret_item) or nil
    reorder.remember(turret_item, wanted, loader_mode)
    local turret_id = read_entity_id(turret_item)
    local pending_entry = turret_id ~= nil and state.pending[turret_id] or nil
    local active_store = turret_id ~= nil and fill.active_store[turret_id] or nil
    local send_job = turret_id ~= nil and fill.send_jobs[turret_id] or nil
    local backed_off, remaining = false, 0
    if turret_id ~= nil then
        backed_off, remaining = logic.is_backed_off(state, turret_id, t)
    end
    local retry_seconds = backed_off and remaining or 0
    -- While every spare box of the chosen type is skipped for this turret, no swap can start: count down to the first
    -- one that may be tried again. Only the panel's scan passes the boxes (aboard_info from api_list_data has none).
    if turret_id ~= nil and wanted ~= nil and aboard_info ~= nil and not logic.has_wanted_loaded(wanted, contained) then
        for _, agg in ipairs(aboard_info.aboard) do
            if agg.identifier == wanted then
                retry_seconds = math.max(
                    retry_seconds, logic.seconds_until_box_allowed(state, turret_id, agg.boxes, read_entity_id, t)
                )
                break
            end
        end
    end
    local shown_store = active_store ~= nil and active_store.via ~= "leftover" and active_store or nil
    local pending_bot = pending_entry ~= nil and pending_entry.bot_name
        or (shown_store ~= nil and shown_store.bot_name or nil)
    local pending_is_top_up = (pending_entry ~= nil and pending_entry.is_top_up == true)
        or (pending_entry == nil and shown_store ~= nil)
    return {
        index = index,
        turret_id = turret_id,
        turret_name = item_display_name(turret_item),
        loader_name = loader_name,
        capacity = capacity,
        loader_mode = loader_mode,
        load_mode = load_mode,
        contained = contained,
        loaded_id = loaded_id,
        loaded_name = loaded_name,
        loaded_condition = loaded_cond,
        loaded_condition_pct = loaded_cond_pct,
        wanted = wanted,
        wanted_name = prefab_display_name(wanted),
        aboard = aboard,
        aboard_text = aboard_text,
        manned_by = detect_turret_gunner(turret_item, turret_comp, bots),
        pending_bot = pending_bot,
        pending_is_top_up = pending_is_top_up,
        send_job_bot = send_job ~= nil and send_job.bot_name or nil,
        backoff_seconds = retry_seconds,
        has_nuclear_failure = turret_id ~= nil and wanted ~= nil and state.nuclear_failures[turret_id] == wanted,
    }
end

local function api_list_data()
    local sub = get_main_sub()
    if sub == nil then
        return false, "no main submarine loaded"
    end
    local turrets, sub_items = collect_sub_turrets(sub)
    local loader_ids = collect_loader_ids(turrets)
    local bots = collect_player_bots()
    local t = now()

    -- Q9: one pass over sub_items buckets free boxes (Condition > 0, not in a turret loader) by identifier
    -- with count and one representative item so CanBeContained runs once per (loader, identifier).
    local free_buckets = {}
    local bucket_ids = {}
    local bucket_count = 0
    for _, item in ipairs(sub_items) do
        if item ~= nil and item.Removed ~= true and is_same_submarine(item.Submarine, sub) then
            local box_id = item_identifier(item)
            if box_id ~= nil then
                local ok_c, cond = pcall(function() return item.Condition end)
                if ok_c and type(cond) == "number" and cond > 0 and not is_in_turret_loader(item, loader_ids) then
                    local bucket = free_buckets[box_id]
                    if bucket == nil then
                        bucket_count = bucket_count + 1
                        bucket_ids[bucket_count] = box_id
                        free_buckets[box_id] = {
                            identifier = box_id,
                            name = item_prefab_display_name(item) or prefab_display_name(box_id),
                            count = 1,
                            sample = item,
                        }
                    else
                        bucket.count = bucket.count + 1
                    end
                end
            end
        end
    end
    table.sort(bucket_ids)

    local accepted_by_loader = {}
    local entries = {}
    for index, turret_item in ipairs(turrets) do
        local loader_item, loader_container = find_loader(turret_item, nil)
        local loader_name = nil
        local capacity = nil
        local cached_loader = nil
        if loader_item ~= nil and loader_container ~= nil then
            loader_name = item_display_name(loader_item)
            capacity = loader_container.Capacity
            local lid = read_entity_id(loader_item)
            if lid ~= nil then
                cached_loader = accepted_by_loader[lid]
            end
            if cached_loader == nil then
                local list = {}
                local parts = {}
                local a_count = 0
                for i = 1, bucket_count do
                    local bucket = free_buckets[bucket_ids[i]]
                    if can_loader_contain(loader_container, bucket.sample) then
                        a_count = a_count + 1
                        list[a_count] = {
                            identifier = bucket.identifier,
                            name = bucket.name,
                            count = bucket.count,
                        }
                        parts[a_count] = bucket.identifier .. " x " .. tostring(bucket.count)
                    end
                end
                cached_loader = {
                    aboard = list,
                    aboard_text = a_count > 0 and table.concat(parts, ", ") or "none",
                }
                if lid ~= nil then
                    accepted_by_loader[lid] = cached_loader
                end
            end
        end
        entries[index] = build_turret_list_entry(
            index,
            turret_item,
            get_component(turret_item, "Turret"),
            loader_item,
            loader_container,
            loader_name,
            capacity,
            cached_loader,
            bots,
            t
        )
    end
    local bot_list = {}
    for i, bot_entry in ipairs(bots) do
        bot_list[i] = { id = bot_entry.id, name = bot_entry.name }
    end
    return true, { turrets = entries, bots = bot_list }
end

local function cmd_list()
    local ok, data = api_list_data()
    if not ok then
        log_line(data)
        return
    end
    if #data.turrets == 0 then
        log_line("no turrets found on main submarine")
        return
    end
    for _, entry in ipairs(data.turrets) do
        log_line(logic.format_list_entry(entry))
    end
end

-- F5 & H3: resolve a cached turret by entity id (validated: not Removed, same sub) with no full item scan.
local function resolve_cached_turret_for_click(turret_id)
    local sub = get_main_sub()
    if sub == nil then
        return nil, nil, nil, "no main submarine loaded"
    end
    local sub_id = read_entity_id(sub)
    local rec, cached_index, tc = scan.get_cached_turret(panel_scan, turret_id, sub_id)
    if tc == nil then
        -- H3: no turret cache for the current sub; leave any running pass alone.
        return nil, nil, nil, "turret list is refreshing; try again in a moment"
    end
    if rec == nil then
        -- H3: turret id missing from a present cache; request a pass without invalidating.
        scan.request_pass(panel_scan)
        return nil, nil, nil, "turret is no longer available"
    end
    if rec.item == nil or is_entity_removed(rec.item)
        or not is_same_submarine(rec.item.Submarine, sub) then
        scan.invalidate_turrets(panel_scan)
        return nil, nil, nil, "turret is no longer available"
    end
    return rec, cached_index, tc, nil
end

-- O3: remembers a panel click for the shout; the first click keeps the ammo wanted before.
local function note_order_change(turret_id, before, after)
    local change = order_changes[turret_id]
    if change == nil then
        order_changes[turret_id] = { before = before or false, after = after or false }
    else
        change.after = after or false
    end
end

-- O3: the player's own character calls out new ammo orders, once for all clicks since the last call. Silent when the
-- clicks cancelled each other out, when swaps are off, or when no character able to act is controlled.
local function api_announce_orders()
    local is_changed = false
    for _, change in pairs(order_changes) do
        is_changed = is_changed or change.before ~= change.after
    end
    order_changes = {}
    if not is_changed or disabled_for_round then
        return false
    end
    local ok, err = pcall(function()
        local character = Character.Controlled
        if character == nil or character.IsDead == true or character.IsIncapacitated == true then
            return
        end
        local text = nil
        if TextManager ~= nil then
            local ok_text, value = pcall(function() return TextManager.Get(ORDER_KEY).Value end)
            if ok_text and type(value) == "string" and value ~= "" and string.lower(value) ~= ORDER_KEY then
                text = value
            end
        end
        -- Minimum gap 0: with a gap the game silently drops the shout of a second menu visit a few seconds later.
        character:Speak(text or ORDER_FALLBACK, nil, 0, ORDER_SPEECH_ID, 0)
    end)
    if not ok then
        report_error("order shout", err, false)
    end
    return ok
end

local function api_set(index, raw_identifier, opts)
    local use_cached = type(opts) == "table" and opts.turret_id ~= nil
    if not use_cached and not is_turret_index(index) then
        return false, "invalid turret index: " .. tostring(index)
    end
    local identifier = logic.normalize_identifier(raw_identifier)
    if identifier == nil or logic.make_want_tag(identifier) == nil then
        return false, "invalid ammo identifier: " .. tostring(raw_identifier)
    end
    local turret_item, turrets, cached_tc, resolve_err
    local display_index = index
    if use_cached then
        local rec, cached_idx
        rec, cached_idx, cached_tc, resolve_err = resolve_cached_turret_for_click(opts.turret_id)
        if rec == nil then
            return false, resolve_err
        end
        turret_item = rec.item
        display_index = cached_idx
    else
        local _
        turret_item, turrets, _, resolve_err = resolve_turret(index)
        if turret_item == nil then
            return false, resolve_err
        end
    end
    local loader_item, loader_container = find_loader(turret_item, nil)
    if loader_item == nil or loader_container == nil then
        return false, "turret [" .. tostring(display_index) .. "] "
            .. item_display_name(turret_item) .. " has no loader"
    end
    local prefab = find_item_prefab(identifier)
    if prefab == nil then
        return false, "unknown item identifier: " .. identifier
    end
    if not can_loader_contain(loader_container, prefab) then
        return false, identifier .. " is not accepted by " .. item_display_name(loader_item)
    end
    if use_cached then
        for i = 1, cached_tc.count do
            local other_rec = cached_tc.turrets[i]
            local other_turret = other_rec.item
            if other_turret ~= nil and not is_entity_removed(other_turret)
                and other_turret ~= turret_item and not is_same_entity(other_turret, turret_item) then
                local other_loader = other_rec.loader_item
                if other_loader == nil or is_entity_removed(other_loader) then
                    other_loader = find_loader(other_turret, nil)
                end
                local is_in_group = type(opts.group) == "table" and opts.group[other_rec.id] == true
                if not is_in_group and other_loader ~= nil and is_same_entity(other_loader, loader_item) then
                    local other_wanted = get_wanted_ammo(other_turret)
                    if other_wanted ~= nil and other_wanted ~= identifier then
                        return false, string.format(
                            "loader %s is shared with [%d] %s (wants %s); clear it or use the same type",
                            item_display_name(loader_item),
                            i,
                            item_display_name(other_turret),
                            other_wanted
                        )
                    end
                end
            end
        end
    else
        for other_index, other_turret in ipairs(turrets) do
            if other_turret ~= turret_item and not is_same_entity(other_turret, turret_item) then
                local other_loader = find_loader(other_turret, nil)
                if other_loader ~= nil and is_same_entity(other_loader, loader_item) then
                    local other_wanted = get_wanted_ammo(other_turret)
                    if other_wanted ~= nil and other_wanted ~= identifier then
                        return false, string.format(
                            "loader %s is shared with [%d] %s (wants %s); clear it or use the same type",
                            item_display_name(loader_item),
                            other_index,
                            item_display_name(other_turret),
                            other_wanted
                        )
                    end
                end
            end
        end
    end
    local ok, prev, err = write_wanted_ammo(turret_item, identifier)
    if not ok then
        return false, "could not set wanted ammo: " .. tostring(err)
    end
    local turret_id = turret_item.ID
    local loader_mode = get_loader_mode(loader_item, loader_container)
    reorder.remember(turret_item, identifier, loader_mode)
    gunner_checks[turret_id] = nil
    logic.invalidate_cache(state, turret_id)
    logic.clear_backoff(state, turret_id)
    logic.clear_topup_wait(state, turret_id)
    logic.clear_box_exclusions(state, turret_id)
    load_item.clear_cache()
    if use_cached then
        note_order_change(turret_id, prev, identifier)
    end
    local t = now()
    if fill.send_jobs[turret_id] ~= nil and fill.send_jobs[turret_id].wanted ~= identifier then
        fill.end_send_job(turret_id, t, "choice changed", false)
    end
    if state.pending[turret_id] ~= nil and state.pending[turret_id].wanted ~= identifier then
        release_pending_swap(turret_id, t, "set", false, false)
    end
    local note = ""
    if loader_mode == logic.LOADER_REFILL then
        reorder.loader(loader_item, loader_container, identifier, nil, t, turret_id)
        if fill.active_store[turret_id] ~= nil then
            fill.maybe_preempt_store_for_first_trip(turret_id, t, true)
        end
        local lm = fill.get_mode(turret_item)
        note = lm == logic.LOAD_MODE_ONE and " (mode: Load one)" or " (mode: Fill)"
    elseif loader_mode == logic.LOADER_MULTI then
        note = " (multi-slot loader: not acted on yet)"
    end
    local prev_note = prev ~= nil and (" (was " .. prev .. ")") or ""
    return true, string.format(
        "set [%d] %s -> %s%s%s",
        display_index, item_display_name(turret_item), identifier, prev_note, note
    )
end

local function cmd_set(index, identifier)
    local _, message = api_set(index, identifier)
    log_line(message)
end

local function api_clear(index_or_all, opts)
    local use_cached = type(opts) == "table" and opts.turret_id ~= nil
    if not use_cached and type(index_or_all) == "string" and string.lower(logic.trim(index_or_all)) == "all" then
        local sub = get_main_sub()
        if sub == nil then
            return false, "no main submarine loaded"
        end
        local turrets = collect_sub_turrets(sub)
        local cleared = 0
        local t = now()
        for _, turret_item in ipairs(turrets) do
            local ok, prev = write_wanted_ammo(turret_item, nil)
            if ok and prev ~= nil then
                cleared = cleared + 1
                local turret_id = turret_item.ID
                reorder.known_turrets[turret_id] = nil
                logic.invalidate_cache(state, turret_id)
                logic.clear_backoff(state, turret_id)
                logic.clear_topup_wait(state, turret_id)
                logic.clear_box_exclusions(state, turret_id)
                if fill.send_jobs[turret_id] ~= nil then
                    fill.end_send_job(turret_id, t, "clear all", false)
                end
                release_pending_swap(turret_id, t, "clear all", false, false)
            end
        end
        load_item.clear_cache()
        local removed_job_ids = {}
        local rj_count = 0
        for job_tid, job in pairs(fill.send_jobs) do
            if job ~= nil and (job.turret_item == nil or job.turret_item.Removed == true) then
                rj_count = rj_count + 1
                removed_job_ids[rj_count] = job_tid
            end
        end
        for i = 1, rj_count do
            fill.end_send_job(removed_job_ids[i], t, "clear all", false)
        end
        local removed_ids = {}
        local r_count = 0
        for pending_id, entry in pairs(state.pending) do
            if entry ~= nil and (entry.turret_item == nil or entry.turret_item.Removed == true) then
                r_count = r_count + 1
                removed_ids[r_count] = pending_id
            end
        end
        for i = 1, r_count do
            release_pending_swap(removed_ids[i], t, "clear all", false, false)
        end
        return true, "cleared wanted ammo on " .. tostring(cleared) .. " turret(s)"
    end
    local turret_item, resolve_err
    local display_index = index_or_all
    if use_cached then
        local rec, cached_idx, _
        rec, cached_idx, _, resolve_err = resolve_cached_turret_for_click(opts.turret_id)
        if rec == nil then
            return false, resolve_err
        end
        turret_item = rec.item
        display_index = cached_idx
    else
        if not is_turret_index(index_or_all) then
            return false, "invalid turret index: " .. tostring(index_or_all)
        end
        local _
        turret_item, _, _, resolve_err = resolve_turret(index_or_all)
        if turret_item == nil then
            return false, resolve_err
        end
    end
    local ok, prev, err = write_wanted_ammo(turret_item, nil)
    if not ok then
        return false, "could not clear wanted ammo: " .. tostring(err)
    end
    local turret_id = turret_item.ID
    reorder.known_turrets[turret_id] = nil
    logic.invalidate_cache(state, turret_id)
    logic.clear_backoff(state, turret_id)
    logic.clear_topup_wait(state, turret_id)
    logic.clear_box_exclusions(state, turret_id)
    load_item.clear_cache()
    local clear_t = now()
    if fill.send_jobs[turret_id] ~= nil then
        fill.end_send_job(turret_id, clear_t, "choice cleared", false)
    end
    release_pending_swap(turret_id, clear_t, "clear", false, false)
    if use_cached then
        note_order_change(turret_id, prev, nil)
    end
    if prev == nil then
        return true, string.format(
            "turret [%d] %s had no wanted ammo", display_index, item_display_name(turret_item)
        )
    end
    return true, string.format(
        "cleared [%d] %s (was %s)", display_index, item_display_name(turret_item), prev
    )
end

local function cmd_clear(parsed)
    local _, message = api_clear(parsed.all and "all" or parsed.index)
    log_line(message)
end

-- O2: the cached turrets of the clicked one's type (same item identifier) that have a loader the mod acts on
-- (single-slot or, S1, a refill loader) accepting this ammo, as { id, index } in row order plus a set of their ids.
-- The clicked turret comes first.
local function find_type_group(clicked, clicked_index, turret_cache, ammo_prefab)
    local group = { { id = clicked.id, index = clicked_index } }
    local ids = { [clicked.id] = true }
    local type_id = item_identifier(clicked.item)
    for i = 1, turret_cache.count do
        local rec = turret_cache.turrets[i]
        if rec.id ~= nil and not ids[rec.id] and rec.item ~= nil and not is_entity_removed(rec.item)
            and item_identifier(rec.item) == type_id and rec.loader_container ~= nil
            and logic.is_loader_mode_acted_on(get_loader_mode(rec.loader_item, rec.loader_container))
            and can_loader_contain(rec.loader_container, ammo_prefab) then
            group[#group + 1] = { id = rec.id, index = i }
            ids[rec.id] = true
        end
    end
    return group, ids
end

-- O2: one click for every turret of a type. Sets the type on all of them; when all already have it, clears it on all.
-- Returns ok, message and the list of turret ids whose rows need a refresh.
local function api_toggle_type(turret_id, raw_identifier)
    local clicked, clicked_index, turret_cache, resolve_err = resolve_cached_turret_for_click(turret_id)
    if clicked == nil then
        return false, resolve_err
    end
    local identifier = logic.normalize_identifier(raw_identifier)
    local prefab = identifier ~= nil and find_item_prefab(identifier) or nil
    if prefab == nil then
        return false, "unknown item identifier: " .. tostring(raw_identifier)
    end
    local type_name = item_display_name(clicked.item)
    local group, ids = find_type_group(clicked, clicked_index, turret_cache, prefab)
    local row_ids, is_set_on_all = {}, true
    for i, member in ipairs(group) do
        row_ids[i] = member.id
        if get_wanted_ammo(turret_cache.turrets_by_id[member.id].record.item) ~= identifier then
            is_set_on_all = false
        end
    end
    local changed, failed_indexes, first_error = 0, {}, nil
    local t = now()
    for _, member in ipairs(group) do
        local ok, message
        local rec = turret_cache.turrets_by_id[member.id].record
        if is_set_on_all then
            ok, message = api_clear(member.index, { turret_id = member.id })
        elseif get_wanted_ammo(rec.item) ~= identifier then
            ok, message = api_set(member.index, identifier, { turret_id = member.id, group = ids })
        else
            -- A refill turret that already held this pick is still reordered right after toggle_type.
            if rec.loader_item ~= nil and rec.loader_container ~= nil then
                reorder.loader(rec.loader_item, rec.loader_container, identifier, nil, t, member.id)
            end
        end
        if ok then
            changed = changed + 1
        elseif ok == false then
            failed_indexes[#failed_indexes + 1] = "[" .. tostring(member.index) .. "]"
            first_error = first_error or message
        end
    end
    local failed_note = ""
    if first_error ~= nil then
        failed_note = string.format("not changed: %s: %s", table.concat(failed_indexes, ", "), first_error)
    end
    if changed == 0 then
        return false, failed_note, row_ids
    end
    local done = is_set_on_all and string.format("cleared %d x %s (was %s)", changed, type_name, identifier)
        or string.format("set %d x %s -> %s", changed, type_name, identifier)
    return true, done .. (failed_note ~= "" and ("; " .. failed_note) or ""), row_ids
end

function fill.read_loader_counts(loader_item, wanted)
    local count = 0
    local cap = 0
    if loader_item ~= nil and not is_entity_removed(loader_item) then
        local contained = read_contained_descriptors(loader_item)
        count = logic.count_usable_wanted(wanted, contained)
        local l_cont = get_component(loader_item, "ItemContainer")
        if l_cont ~= nil then
            local ok_cap, c = pcall(read_loader_capacity, l_cont)
            if ok_cap and type(c) == "number" then
                cap = c
            end
        end
    end
    return count, cap
end

function fill.end_send_job(turret_id, t, reason, keep_first_trip)
    local job = fill.send_jobs[turret_id]
    if job == nil then
        return false
    end
    fill.send_jobs[turret_id] = nil
    local count, cap = fill.read_loader_counts(job.loader_item, job.wanted)
    if reason == "full" then
        log_event(t, "send_end", string.format(
            "send finished: %s holds %d of %d %s",
            tostring(job.turret_name), count, cap, tostring(job.wanted)
        ))
    elseif reason == "no spare" then
        log_event(t, "send_end", string.format(
            "send finished: %s holds %d of %d %s (no spare)",
            tostring(job.turret_name), count, cap, tostring(job.wanted)
        ))
    else
        log_event(t, "send_end", string.format(
            "send stopped (%s): %s holds %d of %d %s",
            tostring(reason), tostring(job.turret_name), count, cap, tostring(job.wanted)
        ))
    end
    local clear_queue = reason == "round end" or reason == "stop" or reason == "disabled"
    local active_store = fill.active_store[turret_id]
    if active_store ~= nil and active_store.via == "send" then
        fill.release_store(turret_id, clear_queue)
    end
    local pend = state.pending[turret_id]
    if pend ~= nil and pend.via == "send" and (not keep_first_trip or pend.is_top_up == true) then
        release_pending_swap(turret_id, t, reason, false, false)
    end
    if clear_queue then
        fill.clear_store_queue(turret_id)
    end
    fill.leftover_idle_since[turret_id] = nil
    return true
end

function fill.record_send_trip_failure(turret_id, t)
    local job = fill.send_jobs[turret_id]
    if job == nil then
        return
    end
    job.consecutive_failures = (job.consecutive_failures or 0) + 1
    if job.consecutive_failures >= fill.MAX_SEND_FAILURES then
        fill.end_send_job(turret_id, t, "2 trips failed", false)
    end
end

function fill.end_all_send_jobs(t, reason)
    local ids = {}
    local count = 0
    for turret_id in pairs(fill.send_jobs) do
        count = count + 1
        ids[count] = turret_id
    end
    for i = 1, count do
        fill.end_send_job(ids[i], t, reason, false)
    end
end

function fill.end_send_jobs_for_bot(bot_id, exclude_turret_id, t, reason)
    if bot_id == nil then
        return
    end
    local ids = {}
    local count = 0
    for turret_id, job in pairs(fill.send_jobs) do
        if turret_id ~= exclude_turret_id and job ~= nil and job.bot_id == bot_id then
            count = count + 1
            ids[count] = turret_id
        end
    end
    for i = 1, count do
        fill.end_send_job(ids[i], t, reason, false)
    end
end

function fill.start_send_job(turret_item, loader_item, loader_container, bot, wanted, obj_mgr, t)
    local turret_id = turret_item.ID
    local turret_name = item_display_name(turret_item)
    local bot_name = tostring(bot.Name or "bot")
    fill.send_jobs[turret_id] = {
        turret_id = turret_id,
        turret_item = turret_item,
        turret_name = turret_name,
        loader_item = loader_item,
        loader_container = loader_container,
        bot = bot,
        bot_id = bot.ID,
        bot_name = bot_name,
        wanted = wanted,
        obj_mgr = obj_mgr,
        started_at = t,
        last_check_at = nil,
        consecutive_failures = 0,
        scan_wait_since = nil,
        foreign_wait_since = nil,
    }
    fill.leftover_idle_since[turret_id] = nil
    log_event(t, "send_start", string.format(
        "send started: %s filling %s (#%s) with %s",
        bot_name, turret_name, tostring(turret_id), tostring(wanted)
    ))
end

function fill.check_send_job_guard(turret_id, job, t)
    job.last_check_at = t
    local turret_tags = get_instance_tags(job.turret_item)
    local wanted_now = logic.get_wanted_from_tags(turret_tags)
    if wanted_now == nil then
        fill.end_send_job(turret_id, t, "choice cleared", false)
        return false
    end
    if wanted_now ~= job.wanted then
        fill.end_send_job(turret_id, t, "choice changed", false)
        return false
    end
    if logic.get_load_mode_from_tags(turret_tags) ~= logic.LOAD_MODE_FILL then
        fill.end_send_job(turret_id, t, "mode changed", true)
        return false
    end
    local bots = collect_player_bots()
    local manned = detect_turret_gunner(job.turret_item, get_component(job.turret_item, "Turret"), bots)
    if manned.kind == "bot" then
        fill.end_send_job(turret_id, t, "gunner took over", false)
        return false
    end
    return true
end

function fill.step_one_send_job(turret_id, t)
    local job = fill.send_jobs[turret_id]
    if job == nil then
        return
    end
    local trip_pending = state.pending[turret_id] ~= nil or fill.active_store[turret_id] ~= nil
    local check_due = job.last_check_at == nil or t < job.last_check_at
        or (t - job.last_check_at) >= GUNNER_CHECK_INTERVAL
    if trip_pending and not check_due then
        return
    end
    if not is_bot_alive(job.bot) then
        fill.end_send_job(turret_id, t, "bot dead or removed", false)
        return
    end
    if fill.is_player_controlled(job.bot) then
        fill.end_send_job(turret_id, t, "player took over", false)
        return
    end
    if job.turret_item == nil or is_entity_removed(job.turret_item) then
        fill.end_send_job(turret_id, t, "turret removed", false)
        return
    end
    local checked_guard = false
    if check_due then
        if not fill.check_send_job_guard(turret_id, job, t) then
            return
        end
        checked_guard = true
    end
    if trip_pending then
        return
    end
    if has_foreign_top_level_move_item(job.obj_mgr) then
        if job.foreign_wait_since == nil or t < job.foreign_wait_since then
            job.foreign_wait_since = t
        elseif (t - job.foreign_wait_since) >= fill.FOREIGN_WAIT_TIMEOUT then
            fill.end_send_job(turret_id, t, "foreign MoveItem timeout", false)
        end
        return
    end
    job.foreign_wait_since = nil
    local loader_item, loader_container = find_loader(job.turret_item, job.bot)
    if loader_item == nil or loader_container == nil
        or get_loader_mode(loader_item, loader_container) ~= logic.LOADER_REFILL then
        fill.end_send_job(turret_id, t, "loader unavailable", false)
        return
    end
    job.loader_item = loader_item
    job.loader_container = loader_container
    reorder.loader(loader_item, loader_container, job.wanted, job.bot, t, turret_id, true)
    local contained = read_contained_descriptors(loader_item)
    local usable_wanted = logic.count_usable_wanted(job.wanted, contained)
    local ok_cap, cap = pcall(read_loader_capacity, loader_container)
    if not ok_cap or type(cap) ~= "number" or cap < 1 then
        fill.end_send_job(turret_id, t, "loader unavailable", false)
        return
    end
    -- A store trip runs before the next top-up trip (and before finishing when full),
    -- but never blocks a first trip when no usable shell of the choice is in the loader.
    if usable_wanted > 0 and fill.has_pending_store(turret_id, t) then
        if not checked_guard then
            if not fill.check_send_job_guard(turret_id, job, t) then
                return
            end
            checked_guard = true
        end
        local store_entry, target_container, target_container_item, store_pos = fill.pop_next_store_item(
            turret_id, job.turret_item, job.bot, t
        )
        if store_entry ~= nil then
            local started = fill.start_store_trip(
                turret_id, job.turret_item, job.bot, "send", nil, job.obj_mgr,
                store_entry, target_container, target_container_item, t, store_pos
            )
            if started then
                return
            end
        end
    end
    if usable_wanted >= cap then
        fill.end_send_job(turret_id, t, "full", false)
        return
    end
    -- Use the published scan if at most 2 minutes old; else request one and wait up to 10 s.
    local pool, loader_ids = nil, nil
    local main_sub = get_main_sub()
    local main_sub_id = read_entity_id(main_sub)
    local turret_sub = job.turret_item.Submarine
    if main_sub ~= nil and main_sub_id ~= nil and turret_sub ~= nil and is_same_submarine(turret_sub, main_sub) then
        local wall_now = get_wall_clock()
        if not is_core_scan_in_fallback(wall_now) then
            local pub = scan.get_published(panel_scan, main_sub_id)
            if is_pool_older_than(pub, wall_now, WATCHED_POOL_MAX_AGE) then
                if job.scan_wait_since == nil or t < job.scan_wait_since then
                    job.scan_wait_since = t
                elseif (t - job.scan_wait_since) >= fill.SCAN_WAIT_TIMEOUT then
                    fill.end_send_job(turret_id, t, "scan timed out", false)
                    return
                end
                gunner_scan_requested = true
                scan.request_pass(panel_scan)
                return
            end
            job.scan_wait_since = nil
            pool = (pub.boxes_by_id ~= nil and pub.boxes_by_id[job.wanted]) or {}
            local tc = scan.get_turret_cache(panel_scan, main_sub_id)
            loader_ids = (tc ~= nil and tc.loader_ids) or pub.loader_ids or {}
        end
    end
    local box, used_loader_ids = find_candidate_box(
        job.turret_item, loader_item, loader_container, job.wanted, job.bot, pool, loader_ids, t
    )
    if box == nil then
        if fill.has_pending_store(turret_id, t) then
            if not checked_guard then
                if not fill.check_send_job_guard(turret_id, job, t) then
                    return
                end
            end
            local store_entry, target_container, target_container_item, store_pos = fill.pop_next_store_item(
                turret_id, job.turret_item, job.bot, t
            )
            if store_entry ~= nil then
                local started = fill.start_store_trip(
                    turret_id, job.turret_item, job.bot, "send", nil, job.obj_mgr,
                    store_entry, target_container, target_container_item, t, store_pos
                )
                if started then
                    return
                end
            end
        end
        fill.end_send_job(turret_id, t, "no spare", false)
        return
    end
    if not checked_guard then
        if not fill.check_send_job_guard(turret_id, job, t) then
            return
        end
    end
    local is_top_up = usable_wanted > 0
    local source_container_item = fill.get_source_container(box, used_loader_ids)
    local before_items = (not is_top_up) and fill.snapshot_loader_items(loader_item, job.wanted) or nil
    local ok_obj, move_obj = pcall(
        new_move_item_objective,
        job.bot, box, job.obj_mgr, loader_container, not is_top_up, SEND_BASE_PRIORITY, not is_top_up
    )
    if not ok_obj then
        fill.end_send_job(turret_id, t, "could not build objective: " .. tostring(move_obj), false)
        return
    end
    local ok_add, add_err = pcall(add_top_level_objective, job.obj_mgr, move_obj)
    if not ok_add then
        fill.end_send_job(turret_id, t, "could not add objective: " .. tostring(add_err), false)
        return
    end
    begin_swap(job.turret_item, loader_item, job.wanted, job.bot, box, "send", move_obj, nil, job.obj_mgr, t, {
        is_top_up = is_top_up,
        source_container_item = source_container_item,
        before_items = before_items,
    })
end

function fill.step_send_jobs(t)
    local ids = {}
    local count = 0
    for turret_id in pairs(fill.send_jobs) do
        count = count + 1
        ids[count] = turret_id
    end
    for i = 1, count do
        fill.step_one_send_job(ids[i], t)
    end
end

function fill.is_bot_gunner_on_gun(turret_item)
    if turret_item == nil or is_entity_removed(turret_item) then
        return false
    end
    local manned = detect_turret_gunner(
        turret_item, get_component(turret_item, "Turret"), collect_player_bots()
    )
    return manned.kind == "bot"
end

function fill.is_bot_busy_for_leftover(bot, obj_mgr)
    for _, p in pairs(state.pending) do
        if p ~= nil and is_same_entity(p.bot, bot) then
            return true
        end
    end
    for _, s in pairs(fill.active_store) do
        if s ~= nil and is_same_entity(s.bot, bot) then
            return true
        end
    end
    for _, j in pairs(fill.send_jobs) do
        if j ~= nil and is_same_entity(j.bot, bot) then
            return true
        end
    end
    return has_foreign_top_level_move_item(obj_mgr)
end

function fill.release_leftover_stores(turret_id, bot, t)
    local ids = nil
    for tid, active in pairs(fill.active_store) do
        if active ~= nil and active.via == "leftover"
            and (tid == turret_id or (bot ~= nil and is_same_entity(active.bot, bot))) then
            if ids == nil then
                ids = {}
            end
            ids[#ids + 1] = tid
        end
    end
    if ids == nil then
        return
    end
    for i = 1, #ids do
        local tid = ids[i]
        if fill.has_ended_store(tid) then
            fill.poll_store(tid, t)
        end
        if fill.active_store[tid] ~= nil and fill.active_store[tid].via == "leftover" then
            fill.release_store(tid, false)
        end
    end
end

function fill.release_leftover_for_wanted(turret_item, loader_container, wanted, bot, loader_ids, t)
    local sub = turret_item.Submarine
    if sub == nil then
        return nil
    end
    local turret_id = turret_item.ID
    local ids = {}
    local count = 0
    for tid, active in pairs(fill.active_store) do
        if active ~= nil and active.via == "leftover" then
            count = count + 1
            ids[count] = tid
        end
    end
    if count == 0 then
        return nil
    end
    table.sort(ids, function(a, b)
        return (tonumber(a) or 0) < (tonumber(b) or 0)
    end)
    for i = 1, count do
        local tid = ids[i]
        if fill.has_ended_store(tid) then
            fill.poll_store(tid, t)
        end
        local active = fill.active_store[tid]
        if active ~= nil and active.via == "leftover" then
            local sh = active.shell
            if sh ~= nil and not is_entity_removed(sh) and item_identifier(sh) == wanted then
                local cond = read_item_condition(sh)
                local sid = read_entity_id(sh)
                if type(cond) == "number" and cond > 0
                    and is_same_submarine(sh.Submarine, sub)
                    and can_loader_contain(loader_container, sh)
                    and not is_ignored_by_ai(sh, bot)
                    and not is_in_turret_loader(sh, loader_ids)
                    and not is_in_other_living_character_inventory(sh, active.bot)
                    and not logic.is_box_reserved(state, sid, turret_id)
                    and not logic.is_box_excluded(state, turret_id, sid, t) then
                    fill.release_store(tid, false)
                    return sh
                end
            end
        end
    end
    return nil
end

function fill.collect_sub_turrets(sub, cache)
    if sub == nil then
        return nil
    end
    local sub_id = read_entity_id(sub) or sub
    if cache ~= nil and cache[sub_id] ~= nil then
        return cache[sub_id]
    end
    local list = {}
    local n = 0
    local main_sub = get_main_sub()
    local main_sub_id = read_entity_id(main_sub)
    local tc = (main_sub ~= nil and main_sub_id ~= nil and is_same_submarine(sub, main_sub))
        and scan.get_turret_cache(panel_scan, main_sub_id) or nil
    if tc ~= nil then
        for i = 1, tc.count do
            local rec = tc.turrets[i]
            if rec ~= nil and rec.item ~= nil and not is_entity_removed(rec.item) then
                local t_comp = rec.comp or get_component(rec.item, "Turret")
                if t_comp ~= nil then
                    n = n + 1
                    list[n] = t_comp
                end
            end
        end
    else
        local turrets = filter_turrets(get_sub_items(sub))
        for i = 1, #turrets do
            local t_item = turrets[i]
            if t_item ~= nil and not is_entity_removed(t_item) then
                local t_comp = get_component(t_item, "Turret")
                if t_comp ~= nil then
                    n = n + 1
                    list[n] = t_comp
                end
            end
        end
    end
    if cache ~= nil then
        cache[sub_id] = list
    end
    return list
end

function fill.is_bot_gunner_with_target(bot, obj_mgr, bot_sub, t, turret_cache)
    if bot == nil then
        return false
    end
    local ok_orders, orders = pcall(function()
        if obj_mgr ~= nil and obj_mgr.CurrentOrders ~= nil then
            return obj_mgr.CurrentOrders
        end
        return bot.CurrentOrders
    end)
    if ok_orders and orders ~= nil then
        for _, order in ipairs(to_list(orders)) do
            if order ~= nil then
                local ok_id, raw_id = pcall(function() return order.Identifier end)
                local oid = ok_id and read_identifier_value(raw_id) or nil
                if oid ~= nil and string.sub(oid, 1, 14) == "operateweapons" then
                    local ok_t, target = pcall(function()
                        if order.TargetItemComponent ~= nil and order.TargetItemComponent.Item ~= nil then
                            return order.TargetItemComponent.Item
                        end
                        return order.TargetEntity
                    end)
                    if ok_t and target ~= nil and not is_entity_removed(target) then
                        local t_comp = get_component(target, "Turret")
                        if t_comp ~= nil and fill.turret_has_target(t_comp, t) then
                            return true
                        end
                    end
                end
            end
        end
    end
    local ok_co, co_item = pcall(function()
        return obj_mgr ~= nil and obj_mgr.CurrentObjective ~= nil
            and obj_mgr.CurrentObjective.Component ~= nil
            and obj_mgr.CurrentObjective.Component.Item or nil
    end)
    if ok_co and co_item ~= nil and not is_entity_removed(co_item) then
        local t_comp = get_component(co_item, "Turret")
        if t_comp ~= nil and fill.turret_has_target(t_comp, t) then
            return true
        end
    end
    local sub_turrets = fill.collect_sub_turrets(bot_sub, turret_cache)
    if sub_turrets ~= nil then
        for i = 1, #sub_turrets do
            local t_comp = sub_turrets[i]
            local ok_u, user = pcall(function() return t_comp.User end)
            if ok_u and user ~= nil and is_same_entity(user, bot) then
                if fill.turret_has_target(t_comp, t) then
                    return true
                end
            end
        end
    end
    return false
end

function fill.can_leftover_entry_go(entry, turret_item, t, turret_cache)
    if entry == nil or entry.leftover_given_up == true or fill.is_store_waiting(turret_item.ID, entry, t)
        or fill.is_shell_reserved(entry.shell) then
        return false, nil
    end
    local bot = entry.removed_by
    if not is_bot_alive(bot) or fill.is_player_controlled(bot) then
        return false, nil
    end
    local ok_bs, bot_sub = pcall(function() return bot.Submarine end)
    local ok_ts, turret_sub = pcall(function() return turret_item.Submarine end)
    if not ok_bs or not ok_ts or not is_same_submarine(bot_sub, turret_sub) then
        return false, nil
    end
    local ok_mgr, obj_mgr = pcall(function()
        return bot.AIController ~= nil and bot.AIController.ObjectiveManager or nil
    end)
    if not ok_mgr or obj_mgr == nil then
        return false, nil
    end
    if fill.is_bot_busy_for_leftover(bot, obj_mgr) then
        return false, nil
    end
    if fill.is_bot_gunner_with_target(bot, obj_mgr, bot_sub, t, turret_cache) then
        return false, nil
    end
    return true, obj_mgr
end

function fill.prune_forgettable_stores(turret_id, q)
    local idx = 1
    while idx <= #q do
        local e = q[idx]
        if e == nil or (not fill.is_shell_reserved(e.shell)
            and fill.is_shell_forgettable(e.shell, e.removed_by)) then
            table.remove(q, idx)
        else
            idx = idx + 1
        end
    end
    if #q == 0 then
        fill.clear_store_queue(turret_id)
        return false
    end
    return true
end

function fill.step_one_leftover_turret(turret_id, t, shared)
    local q = fill.store_queue[turret_id]
    if q == nil or #q == 0 then
        fill.clear_store_queue(turret_id)
        return
    end
    if fill.send_jobs[turret_id] ~= nil
        or state.pending[turret_id] ~= nil
        or fill.active_store[turret_id] ~= nil then
        fill.leftover_idle_since[turret_id] = nil
        return
    end
    if not fill.prune_forgettable_stores(turret_id, q) then
        return
    end
    local turret_item = q[1].turret_item
    if turret_item == nil or is_entity_removed(turret_item) then
        fill.clear_store_queue(turret_id)
        return
    end
    local any_eligible = false
    for pos = 1, #q do
        if q[pos].leftover_given_up ~= true and not fill.is_store_waiting(turret_id, q[pos], t) then
            any_eligible = true
            break
        end
    end
    if not any_eligible then
        return
    end
    if shared.bots == nil then
        shared.bots = collect_player_bots()
    end
    local manned = detect_turret_gunner(turret_item, get_component(turret_item, "Turret"), shared.bots)
    if manned.kind == "bot" then
        fill.leftover_idle_since[turret_id] = nil
        return
    end
    local idle_since = fill.leftover_idle_since[turret_id]
    if idle_since == nil or t < idle_since then
        fill.leftover_idle_since[turret_id] = t
        return
    end
    if (t - idle_since) < fill.LEFTOVER_IDLE_WAIT then
        return
    end
    for pos = 1, #q do
        local entry = q[pos]
        local can_go, obj_mgr = fill.can_leftover_entry_go(entry, turret_item, t, shared.turret_cache)
        if can_go then
            local bot = entry.removed_by
            local chosen_item, target_container = fill.choose_store_container(turret_id, entry, turret_item, bot)
            if chosen_item ~= nil and target_container ~= nil then
                table.remove(q, pos)
                if #q == 0 then
                    fill.store_queue[turret_id] = nil
                end
                local started = fill.start_store_trip(
                    turret_id, turret_item, bot, "leftover", nil, obj_mgr,
                    entry, target_container, chosen_item, t, pos
                )
                if started then
                    fill.leftover_idle_since[turret_id] = nil
                end
                return
            end
            fill.wait_for_room(turret_id, entry, bot, t)
        end
    end
end

function fill.step_leftovers(t)
    local ids = {}
    local count = 0
    for turret_id in pairs(fill.store_queue) do
        count = count + 1
        ids[count] = turret_id
    end
    if count == 0 then
        return
    end
    table.sort(ids, function(a, b)
        return (tonumber(a) or 0) < (tonumber(b) or 0)
    end)
    local shared = { bots = nil, turret_cache = {} }
    for i = 1, count do
        fill.step_one_leftover_turret(ids[i], t, shared)
    end
end

function fill.set_one_load_mode(turret_item, display_index, mode, t)
    local loader_item, loader_container = find_loader(turret_item, nil)
    if loader_item == nil or loader_container == nil then
        return false, "turret [" .. tostring(display_index) .. "] "
            .. item_display_name(turret_item) .. " has no loader"
    end
    local loader_mode = get_loader_mode(loader_item, loader_container)
    if loader_mode ~= logic.LOADER_REFILL then
        return false, "turret [" .. tostring(display_index) .. "] "
            .. item_display_name(turret_item) .. " does not use a railgun loader"
    end
    local ok, prev, err = fill.write_mode(turret_item, mode)
    if not ok then
        return false, "could not set load mode: " .. tostring(err)
    end
    local turret_id = turret_item.ID
    logic.clear_topup_wait(state, turret_id)
    logic.invalidate_cache(state, turret_id)
    gunner_checks[turret_id] = nil
    load_item.clear_cache()
    if mode == logic.LOAD_MODE_ONE then
        if fill.send_jobs[turret_id] ~= nil then
            fill.end_send_job(turret_id, t, "mode changed", true)
        end
        if state.pending[turret_id] ~= nil and state.pending[turret_id].is_top_up == true then
            release_pending_swap(turret_id, t, "mode changed", false, false)
        end
    end
    local label = mode == logic.LOAD_MODE_ONE and "Load one" or "Fill"
    local prev_note = prev ~= nil and prev ~= mode
        and (" (was " .. (prev == logic.LOAD_MODE_ONE and "Load one" or "Fill") .. ")") or ""
    return true, string.format(
        "mode [%d] %s -> %s%s", display_index, item_display_name(turret_item), label, prev_note
    )
end

function fill.api_set_load_mode(index, raw_mode, opts)
    local use_cached = type(opts) == "table" and opts.turret_id ~= nil
    if not use_cached and not is_turret_index(index) then
        return false, "invalid turret index: " .. tostring(index)
    end
    local mode = logic.normalize_load_mode(raw_mode)
    if mode == nil then
        return false, "invalid load mode: " .. tostring(raw_mode) .. " (use fill or one)"
    end
    local t = now()
    if use_cached then
        local rec, cached_idx, cached_tc, resolve_err = resolve_cached_turret_for_click(opts.turret_id)
        if rec == nil then
            return false, resolve_err
        end
        if opts.all_of_type == true then
            local type_id = item_identifier(rec.item)
            local type_name = item_display_name(rec.item)
            local group = { { id = rec.id, index = cached_idx, item = rec.item } }
            local seen = { [rec.id] = true }
            for i = 1, cached_tc.count do
                local other = cached_tc.turrets[i]
                if other.id ~= nil and not seen[other.id] and other.item ~= nil
                    and not is_entity_removed(other.item) and item_identifier(other.item) == type_id
                    and other.loader_item ~= nil and other.loader_container ~= nil
                    and get_loader_mode(other.loader_item, other.loader_container) == logic.LOADER_REFILL then
                    group[#group + 1] = { id = other.id, index = i, item = other.item }
                    seen[other.id] = true
                end
            end
            local row_ids, changed, first_err = {}, 0, nil
            for i, member in ipairs(group) do
                row_ids[i] = member.id
                local ok_m, msg_m = fill.set_one_load_mode(member.item, member.index, mode, t)
                if ok_m then
                    changed = changed + 1
                else
                    first_err = first_err or msg_m
                end
            end
            if changed == 0 then
                return false, first_err or "could not change load mode", row_ids
            end
            local label = mode == logic.LOAD_MODE_ONE and "Load one" or "Fill"
            return true, string.format("mode %d x %s -> %s", changed, type_name, label), row_ids
        end
        return fill.set_one_load_mode(rec.item, cached_idx, mode, t)
    end
    local turret_item, _, _, resolve_err = resolve_turret(index)
    if turret_item == nil then
        return false, resolve_err
    end
    return fill.set_one_load_mode(turret_item, index, mode, t)
end

function fill.cmd_mode(index, mode)
    local _, message = fill.api_set_load_mode(index, mode)
    log_line(message)
end

-- turretammo send <bot name> <turret index> (panel passes exact character id + turret_id).
local function api_send_body(bot_query, index, opts)
    if disabled_for_round then
        return false, "mod behaviour is disabled for this round"
    end
    local use_cached = type(opts) == "table" and opts.turret_id ~= nil
    if not use_cached and not is_turret_index(index) then
        return false, "invalid turret index: " .. tostring(index)
    end
    local turret_item, turrets, sub_items, cached_tc, resolve_err
    local display_index = index
    if use_cached then
        local rec, cached_idx
        rec, cached_idx, cached_tc, resolve_err = resolve_cached_turret_for_click(opts.turret_id)
        if rec == nil then
            return false, resolve_err
        end
        turret_item = rec.item
        display_index = cached_idx
        turrets = {}
        for i = 1, cached_tc.count do
            turrets[i] = cached_tc.turrets[i].item
        end
    else
        turret_item, turrets, sub_items, resolve_err = resolve_turret(index)
        if turret_item == nil then
            return false, resolve_err
        end
    end
    local bots = collect_player_bots()
    local entry, match_reason
    if type(bot_query) == "number" then
        entry, match_reason = logic.resolve_bot_by_id(bot_query, bots)
    else
        entry, match_reason = logic.resolve_bot_name(bot_query, bots)
    end
    if entry == nil then
        return false, "bot '" .. tostring(bot_query) .. "' " .. tostring(match_reason)
    end
    local bot = entry.character
    local turret_id = turret_item.ID
    local t = now()
    if logic.has_pending_swap(state, turret_id) then
        local outcome = poll_turret_pending(turret_id, t)
        if outcome == "pending" then
            return false, "swap already pending for [" .. tostring(display_index) .. "] "
                .. item_display_name(turret_item)
        end
    end
    if fill.send_jobs[turret_id] ~= nil then
        return false, "fill job already running for [" .. tostring(display_index) .. "] "
            .. item_display_name(turret_item)
    end
    local norm_bot_name = logic.normalize_identifier(entry.name)
    for other_tid, p_entry in pairs(state.pending) do
        if other_tid ~= turret_id and p_entry ~= nil and fill.send_jobs[other_tid] == nil then
            local same_bot = (bot.ID ~= nil and p_entry.bot_id == bot.ID)
                or (bot.ID == nil and norm_bot_name ~= nil
                    and logic.normalize_identifier(p_entry.bot_name) == norm_bot_name)
            if same_bot and poll_turret_pending(other_tid, t) == "pending" then
                local other_label = tostring(p_entry.turret_name or "turret")
                    .. " (#" .. tostring(other_tid) .. ")"
                for i, t_item in ipairs(turrets) do
                    if t_item ~= nil and t_item.ID == other_tid then
                        other_label = "[" .. tostring(i) .. "] "
                            .. tostring(p_entry.turret_name or item_display_name(t_item))
                        break
                    end
                end
                return false, entry.name .. " already has a swap pending for " .. other_label
            end
        end
    end
    for other_tid, s_entry in pairs(fill.active_store) do
        if other_tid ~= turret_id and s_entry ~= nil and s_entry.via ~= "leftover"
            and fill.send_jobs[other_tid] == nil then
            local same_bot = (bot.ID ~= nil and s_entry.bot_id == bot.ID)
                or (bot.ID == nil and norm_bot_name ~= nil
                    and logic.normalize_identifier(s_entry.bot_name) == norm_bot_name)
            if same_bot and fill.poll_store(other_tid, t) == "pending" then
                return false, entry.name .. " is busy storing ammo for "
                    .. tostring(s_entry.turret_name or "turret")
            end
        end
    end
    local wanted = get_wanted_ammo(turret_item)
    local loader_item, loader_container = nil, nil
    local contained = nil
    local loader_mode = nil
    local load_mode = nil
    local reorder_did_move = false
    local fill_wanted_count = nil
    local fill_cap = nil
    if wanted ~= nil then
        loader_item, loader_container = find_loader(turret_item, bot)
        if loader_item ~= nil and loader_container ~= nil then
            contained = read_contained_descriptors(loader_item)
            loader_mode = get_loader_mode(loader_item, loader_container)
            if loader_mode == logic.LOADER_REFILL then
                load_mode = fill.get_mode(turret_item)
                local is_fill = load_mode == logic.LOAD_MODE_FILL
                local reorder_res, wanted_count, cap = reorder.loader(
                    loader_item, loader_container, wanted, bot, t, turret_id, is_fill
                )
                if not is_fill then
                    if reorder_res == "reordered" then
                        return true, string.format(
                            "reordered [%d] %s: %s is now the next shot",
                            display_index, item_display_name(turret_item), wanted
                        )
                    end
                    if reorder_res == "already_first" then
                        return false, "no swap needed for [" .. tostring(display_index) .. "] (already_loaded)"
                    end
                    if reorder_res == "skip" then
                        if logic.has_wanted_loaded(wanted, contained) then
                            return false, "no swap needed for [" .. tostring(display_index) .. "] (already_loaded)"
                        end
                    elseif reorder_res ~= "no_pick" and reorder_res ~= "none" then
                        if reorder_res == "waiting" or logic.has_wanted_loaded(wanted, contained) then
                            return false, string.format(
                                "could not reorder [%d] %s (%s is already in the loader)",
                                display_index, item_display_name(turret_item), wanted
                            )
                        end
                        return false, string.format(
                            "could not reorder [%d] %s", display_index, item_display_name(turret_item)
                        )
                    end
                else
                    if reorder_res == "reordered" then
                        reorder_did_move = true
                        contained = read_contained_descriptors(loader_item)
                    end
                    if reorder_res == "failed" then
                        if logic.has_wanted_loaded(wanted, contained) then
                            return false, string.format(
                                "could not reorder [%d] %s (%s is already in the loader)",
                                display_index, item_display_name(turret_item), wanted
                            )
                        end
                        return false, string.format(
                            "could not reorder [%d] %s", display_index, item_display_name(turret_item)
                        )
                    end
                    if type(wanted_count) == "number" and type(cap) == "number" then
                        fill_wanted_count = wanted_count
                        fill_cap = cap
                        if wanted_count >= cap then
                            if reorder_did_move then
                                return true, string.format(
                                    "reordered [%d] %s: %s is now the next shot",
                                    display_index, item_display_name(turret_item), wanted
                                )
                            end
                            return false, "no swap needed for [" .. tostring(display_index) .. "] (already_loaded)"
                        end
                    end
                end
            elseif logic.is_loader_mode_acted_on(loader_mode) and logic.has_wanted_loaded(wanted, contained) then
                return false, "no swap needed for [" .. tostring(display_index) .. "] (already_loaded)"
            end
        end
    end
    local backed_off, remaining = logic.is_backed_off(state, turret_id, t)
    if backed_off then
        if reorder_did_move then
            return true, string.format(
                "reordered [%d] %s: %s is now the next shot",
                display_index, item_display_name(turret_item), wanted
            )
        end
        return false, string.format(
            "turret [%d] %s is backed off (%.0fs left)",
            display_index, item_display_name(turret_item), remaining
        )
    end
    if wanted == nil then
        return false, "turret [" .. tostring(display_index) .. "] has no wanted ammo; run turretammo set first"
    end
    if loader_item == nil or loader_container == nil then
        return false, "turret [" .. tostring(display_index) .. "] has no loader"
    end
    local mismatched, reason
    if fill_wanted_count ~= nil and fill_cap ~= nil then
        if fill_wanted_count == 0 then
            mismatched, reason = true, "mismatch"
        elseif fill_wanted_count < fill_cap then
            mismatched, reason = true, "top_up"
        else
            mismatched, reason = false, "already_loaded"
        end
    else
        mismatched, reason = logic.is_loader_mismatched(
            wanted, loader_container.Capacity, contained, loader_mode, load_mode
        )
    end
    if not mismatched then
        return false, "no swap needed for [" .. tostring(display_index) .. "] (" .. tostring(reason) .. ")"
    end
    local loader_ids
    local candidate_pool
    if use_cached then
        loader_ids = cached_tc.loader_ids
        local pub = scan.get_published(panel_scan, cached_tc.sub_id)
        candidate_pool = (pub ~= nil and pub.boxes_by_id ~= nil and pub.boxes_by_id[wanted]) or {}
    else
        loader_ids = collect_loader_ids(turrets)
        candidate_pool = sub_items
    end
    local box, used_loader_ids = find_candidate_box(
        turret_item, loader_item, loader_container, wanted, bot, candidate_pool, loader_ids, t
    )
    if box == nil then
        local released_shell = fill.release_leftover_for_wanted(
            turret_item, loader_container, wanted, bot, loader_ids, t
        )
        if released_shell ~= nil then
            local retry_pool = candidate_pool
            if use_cached then
                retry_pool = {}
                local n = 0
                if type(candidate_pool) == "table" then
                    for i = 1, #candidate_pool do
                        n = n + 1
                        retry_pool[n] = candidate_pool[i]
                    end
                end
                n = n + 1
                retry_pool[n] = released_shell
            end
            box, used_loader_ids = find_candidate_box(
                turret_item, loader_item, loader_container, wanted, bot, retry_pool, loader_ids, t
            )
        end
    end
    if box == nil then
        if reorder_did_move then
            return true, string.format(
                "reordered [%d] %s: %s is now the next shot",
                display_index, item_display_name(turret_item), wanted
            )
        end
        if use_cached then
            scan.request_pass(panel_scan)
            return false, "no usable " .. wanted .. " box found for " .. entry.name
                .. "; counting again, try again in a few seconds"
        end
        return false, "no usable " .. wanted .. " box aboard for " .. entry.name
    end
    local ok_mgr, obj_mgr = pcall(function()
        return bot.AIController ~= nil and bot.AIController.ObjectiveManager or nil
    end)
    if not ok_mgr or obj_mgr == nil then
        return false, "could not read ObjectiveManager for " .. entry.name
    end
    if has_foreign_top_level_move_item(obj_mgr) then
        return false, entry.name .. " already has another MoveItem objective active"
    end
    local is_refill = loader_mode == logic.LOADER_REFILL
    local is_fill = is_refill and load_mode == logic.LOAD_MODE_FILL
    local is_top_up = is_fill and reason == "top_up"
    local store_removed = not is_top_up and logic.should_store_removed(is_refill, contained)
    local remove_existing = not is_top_up
    local ok_obj, move_obj = pcall(
        new_move_item_objective,
        bot, box, obj_mgr, loader_container, store_removed, SEND_BASE_PRIORITY, remove_existing
    )
    if not ok_obj then
        return false, "could not build swap objective: " .. tostring(move_obj)
    end
    local ok_add, add_err = pcall(add_top_level_objective, obj_mgr, move_obj)
    if not ok_add then
        return false, "could not add objective to " .. entry.name .. ": " .. tostring(add_err)
    end
    -- Another Send for this bot ends any previous Fill Send job it was running,
    -- and ends any leftover store trip on this turret or by this bot.
    fill.end_send_jobs_for_bot(bot.ID, turret_id, t, "another Send for " .. entry.name)
    fill.release_leftover_stores(turret_id, bot, t)
    logic.clear_topup_wait(state, turret_id)
    local source_container_item = is_fill and fill.get_source_container(box, used_loader_ids) or nil
    local before_items = (is_fill and not is_top_up) and fill.snapshot_loader_items(loader_item, wanted) or nil
    if is_fill then
        fill.start_send_job(turret_item, loader_item, loader_container, bot, wanted, obj_mgr, t)
    end
    begin_swap(turret_item, loader_item, wanted, bot, box, "send", move_obj, nil, obj_mgr, t, {
        is_top_up = is_top_up,
        source_container_item = source_container_item,
        before_items = before_items,
    })
    return true, string.format(
        "sent %s to [%d] %s (%s)", entry.name, display_index, item_display_name(turret_item), wanted
    )
end

local function api_send(bot_query, index, opts)
    local start_real = read_real_clock_safe()
    local ok, message = api_send_body(bot_query, index, opts)
    finish_slow_check("send", start_real)
    return ok, message
end

local function cmd_send(bot_query, index)
    local _, message = api_send(bot_query, index)
    log_line(message)
end

local function api_status_data()
    local t = now()
    if not is_paused() then
        poll_all_pending(t)
    end
    local mode = disabled_for_round and "disabled" or "active"

    local p_keys = {}
    local p_count = 0
    for name in pairs(patch_status) do
        p_count = p_count + 1
        p_keys[p_count] = name
    end
    table.sort(p_keys)
    local patches_list = {}
    for i = 1, p_count do
        patches_list[i] = p_keys[i] .. "=" .. tostring(patch_status[p_keys[i]])
    end

    local pending_list = {}
    local pend_count = 0
    for turret_id, entry in pairs(state.pending) do
        pend_count = pend_count + 1
        pending_list[pend_count] = string.format(
            "#%s %s -> %s (bot %s, %.0fs)",
            tostring(turret_id), tostring(entry.turret_name), tostring(entry.wanted),
            tostring(entry.bot_name), math.max(0, t - entry.started_at)
        )
    end
    table.sort(pending_list)

    local bo_keys = {}
    local bo_key_count = 0
    for turret_id in pairs(state.backoffs) do
        bo_key_count = bo_key_count + 1
        bo_keys[bo_key_count] = turret_id
    end
    local backoff_list = {}
    local bo_count = 0
    for i = 1, bo_key_count do
        local turret_id = bo_keys[i]
        local active, remaining = logic.is_backed_off(state, turret_id, t)
        if active then
            bo_count = bo_count + 1
            backoff_list[bo_count] = string.format("#%s (%.0fs left)", tostring(turret_id), remaining)
        end
    end
    table.sort(backoff_list)

    local events_copy = {}
    for i, ev in ipairs(state.events) do
        events_copy[i] = {
            at = ev.at,
            kind = ev.kind,
            message = ev.message,
        }
    end

    return true, {
        version = VERSION,
        mode = mode,
        disabled = disabled_for_round,
        patches = patches_list,
        pending = pending_list,
        backoffs = backoff_list,
        events = events_copy,
        event_seq = event_seq,
    }
end

local function cmd_status()
    local _, data = api_status_data()
    log_line("status: v" .. data.version .. " (" .. data.mode .. ")")
    log_line("patches: " .. (#data.patches > 0 and table.concat(data.patches, ", ") or "none"))
    log_line("pending swaps: " .. (#data.pending > 0 and table.concat(data.pending, "; ") or "none"))
    log_line("back-offs: " .. (#data.backoffs > 0 and table.concat(data.backoffs, ", ") or "none"))
    if #data.events == 0 then
        log_line("events: none")
    else
        log_line("events (last " .. tostring(#data.events) .. "):")
        for _, ev in ipairs(data.events) do
            log_line(string.format("  [%.1fs %s] %s", ev.at, ev.kind, ev.message))
        end
    end
end

local function handle_command(raw_args)
    local tokens = to_list(raw_args)
    local parsed = logic.parse_command(tokens)
    if parsed.cmd == "help" then
        log_line("usage: " .. USAGE)
    elseif parsed.cmd == "error" then
        log_line(parsed.message)
    elseif parsed.cmd == "list" then
        cmd_list()
    elseif parsed.cmd == "set" then
        cmd_set(parsed.index, parsed.identifier)
    elseif parsed.cmd == "clear" then
        cmd_clear(parsed)
    elseif parsed.cmd == "mode" then
        fill.cmd_mode(parsed.index, parsed.mode)
    elseif parsed.cmd == "send" then
        cmd_send(parsed.bot_name, parsed.index)
    elseif parsed.cmd == "status" then
        cmd_status()
    end
end

local function handle_command_guarded(raw_args)
    local ok, err = pcall(handle_command, raw_args)
    if not ok then
        report_error("command", err, false)
    end
end

-- Load Items steering via After patch on private Barotrauma.AIObjectiveLoadItem.IsValidContainable(Item).
function load_item.find_picked_turret(loader_item, loader_container)
    if loader_item == nil or loader_container == nil or is_entity_removed(loader_item) then
        return nil, nil
    end
    local loader_mode = get_loader_mode(loader_item, loader_container)
    if not logic.is_loader_mode_acted_on(loader_mode) then
        return nil, nil
    end
    if get_component(loader_item, "Turret") ~= nil then
        local wanted = get_wanted_ammo(loader_item)
        if wanted ~= nil then
            return loader_item, wanted
        end
    end
    local ok_links, links = pcall(function() return loader_item.linkedTo end)
    if ok_links and links ~= nil then
        for _, entity in ipairs(to_list(links)) do
            if entity ~= nil and not is_entity_removed(entity) and get_component(entity, "Turret") ~= nil then
                local wanted = get_wanted_ammo(entity)
                if wanted ~= nil then
                    return entity, wanted
                end
            end
        end
    end
    local loader_id = read_entity_id(loader_item)
    if loader_id ~= nil then
        local main_sub = get_main_sub()
        local tc = scan.get_turret_cache(panel_scan, read_entity_id(main_sub))
        local ok_sub, loader_sub = pcall(function() return loader_item.Submarine end)
        if tc ~= nil and ok_sub and is_same_submarine(loader_sub, main_sub) then
            for i = 1, tc.count do
                local rec = tc.turrets[i]
                if rec ~= nil and rec.loader_id == loader_id
                    and rec.item ~= nil and not is_entity_removed(rec.item) then
                    local wanted = get_wanted_ammo(rec.item)
                    if wanted ~= nil then
                        return rec.item, wanted
                    end
                end
            end
        end
    end
    return nil, nil
end

function load_item.prune_cache(t)
    local kept = {}
    local count = 0
    for obj, entry in pairs(load_item.cache) do
        local completed, abandoned = read_objective_flags(obj)
        if not completed and not abandoned and t >= entry.at and (t - entry.at) < load_item.CACHE_TTL then
            kept[obj] = entry
            count = count + 1
        end
    end
    if count >= load_item.CACHE_MAX then
        load_item.cache = {}
        load_item.cache_count = 0
    else
        load_item.cache = kept
        load_item.cache_count = count
    end
end

function load_item.store_cache(instance, t, answer)
    if load_item.cache[instance] == nil then
        if load_item.cache_count >= load_item.CACHE_MAX then
            load_item.prune_cache(t)
        end
        load_item.cache_count = load_item.cache_count + 1
    end
    load_item.cache[instance] = answer
end

function load_item.store_search_cache(loader_key, t, by_id, loader_ids, failed)
    if load_item.search_cache[loader_key] == nil then
        if load_item.search_count >= load_item.SEARCH_MAX then
            load_item.search_cache = {}
            load_item.search_count = 0
        end
        load_item.search_count = load_item.search_count + 1
    end
    load_item.search_cache[loader_key] = {
        at = t,
        by_id = by_id,
        loader_ids = loader_ids,
        failed = failed == true,
    }
end

-- Direct submarine search fallback used only when no published shared scan exists, off the main sub, or while the
-- core scan is in its failure fallback with an old list; capped at one search per loader and second.
function load_item.search_spares_direct(loader_item, loader_container, t)
    local loader_key = read_entity_id(loader_item) or loader_item
    local cached = load_item.search_cache[loader_key]
    if cached ~= nil and t >= cached.at and (t - cached.at) < load_item.CACHE_TTL then
        return cached.by_id, cached.loader_ids, cached.failed == true
    end
    local sub = loader_item.Submarine
    if sub == nil then
        return nil, nil, false
    end
    local ok_items, raw_items = pcall(function() return sub.GetItems(false) end)
    if not ok_items then
        report_error("AIObjectiveLoadItem.IsValidContainable", raw_items, false)
        load_item.store_search_cache(loader_key, t, nil, nil, true)
        return nil, nil, true
    end
    local sub_items, ok_list = to_list_checked(raw_items)
    if not ok_list then
        report_error("AIObjectiveLoadItem.IsValidContainable", "could not iterate submarine items", false)
        load_item.store_search_cache(loader_key, t, nil, nil, true)
        return nil, nil, true
    end
    local loader_ids = collect_loader_ids(filter_turrets(sub_items))
    local by_id = {}
    local accept = {}
    for _, item in ipairs(sub_items) do
        if item ~= nil and not is_entity_removed(item) and is_same_submarine(item.Submarine, sub) then
            local bid, prefab = read_item_id_and_prefab(item)
            if bid ~= nil then
                local ok_acc = accept[bid]
                if ok_acc == nil then
                    ok_acc = can_loader_contain(loader_container, prefab ~= nil and prefab or item)
                    accept[bid] = ok_acc
                end
                if ok_acc then
                    local cond = read_item_condition(item)
                    if type(cond) == "number" and cond > 0 and not is_in_turret_loader(item, loader_ids) then
                        local list = by_id[bid]
                        if list == nil then
                            by_id[bid] = { item }
                        else
                            list[#list + 1] = item
                        end
                    end
                end
            end
        end
    end
    load_item.store_search_cache(loader_key, t, by_id, loader_ids, false)
    return by_id, loader_ids, false
end

function load_item.get_pick_spares(loader_item, loader_container, wanted, t)
    local main_sub = get_main_sub()
    local main_sub_id = read_entity_id(main_sub)
    local loader_sub = loader_item.Submarine
    if main_sub ~= nil and main_sub_id ~= nil and loader_sub ~= nil and is_same_submarine(loader_sub, main_sub) then
        local wall_now = get_wall_clock()
        local pub = scan.get_published(panel_scan, main_sub_id)
        if pub ~= nil and pub.boxes_by_id ~= nil then
            local is_old = is_pool_older_than(pub, wall_now, GUNNER_SCAN_MAX_AGE)
            if is_old and not is_core_scan_in_fallback(wall_now) then
                gunner_scan_requested = true
                scan.request_pass(panel_scan)
            end
            local listed = pub.boxes_by_id[wanted] or {}
            local tc = scan.get_turret_cache(panel_scan, main_sub_id)
            local listed_loader_ids = (tc ~= nil and tc.loader_ids) or pub.loader_ids
            if not is_old or not is_core_scan_in_fallback(wall_now) then
                return listed, listed_loader_ids, false
            end
        end
        if not is_core_scan_in_fallback(wall_now) then
            gunner_scan_requested = true
            scan.request_pass(panel_scan)
        end
    end
    local by_id, loader_ids, search_failed = load_item.search_spares_direct(loader_item, loader_container, t)
    return (by_id ~= nil and by_id[wanted]) or {}, loader_ids, search_failed
end

-- How far the game's item search (Character.FindItem) reckons a box to be: sideways distance plus five times the height
-- difference when that is over 100, to the outermost holder of the box. Unreadable positions count as near (0).
function load_item.read_distance(item, bot)
    local ok_owner, owner = pcall(function() return item.GetRootInventoryOwner() end)
    local ix, iy = read_world_pos(ok_owner and owner or item)
    local bx, by = read_world_pos(bot)
    if type(ix) ~= "number" or type(iy) ~= "number" or type(bx) ~= "number" or type(by) ~= "number" then
        return 0
    end
    local height = math.abs(by - iy)
    return math.abs(bx - ix) + (height > 100 and height * 5 or 0)
end

-- Whether the game's search can find the box for this bot.
function load_item.is_findable_by_bot(item, bot)
    local ok_hull, hull = pcall(function() return item.CurrentHull end)
    if ok_hull and hull == nil then
        return false
    end
    if bot == nil then
        return true
    end
    local ok_int, interactable = pcall(function()
        if item.IsInteractable ~= nil then
            return item.IsInteractable(bot)
        end
        return nil
    end)
    if ok_int and type(interactable) == "boolean" and not interactable then
        return false
    end
    return load_item.read_distance(item, bot) < load_item.MAX_DISTANCE
end

function load_item.is_held_by_bot(bot, item)
    if bot == nil or item == nil then
        return false
    end
    local ok, held = pcall(function()
        if bot.HasItem ~= nil then
            return bot.HasItem(item)
        end
        return false
    end)
    return ok and held == true
end

function load_item.read_target_item(instance)
    if instance == nil then
        return nil
    end
    local ok, target = pcall(function() return instance.targetItem end)
    if ok then
        return target
    end
    return nil
end

function load_item.call_is_valid(instance, item)
    return instance.IsValidContainable(item)
end

-- Condition percentage of a box that still exists and is not empty, else nil.
function load_item.read_spare_pct(spare)
    if spare == nil or is_entity_removed(spare) then
        return nil
    end
    local cond = read_item_condition(spare)
    if type(cond) ~= "number" or cond <= 0 then
        return nil
    end
    local pct = read_item_condition_pct(spare, cond)
    if type(pct) == "number" and pct > 0 then
        return pct
    end
    return nil
end

-- Whether this bot could take the spare now: not loaded in a turret, not reserved, findable, valid for the game.
function load_item.is_spare_takeable(instance, spare, loader_ids, bot)
    if is_in_turret_loader(spare, loader_ids) then
        return false
    end
    local sid = read_entity_id(spare)
    if sid ~= nil and logic.is_box_reserved(state, sid, nil) then
        return false
    end
    if not load_item.is_findable_by_bot(spare, bot) then
        return false
    end
    load_item.reentrant = true
    local ok_valid, valid = pcall(load_item.call_is_valid, instance, spare)
    load_item.reentrant = false
    if not ok_valid then
        report_error("AIObjectiveLoadItem.IsValidContainable", valid, false)
        return false
    end
    return valid == true
end

-- True while the box an answer rests on can still be taken.
function load_item.is_answer_good(instance, entry, bot)
    return load_item.read_spare_pct(entry.lowest_item) ~= nil
        and load_item.is_spare_takeable(instance, entry.lowest_item, entry.loader_ids, bot)
end

-- The most-used box of the pick this objective may load, as lowest_pct and lowest_item (both nil when there is none).
-- Returns nil when the search failed.
function load_item.get_pick_answer(instance, loader_item, loader_container, wanted, bot, t)
    local entry = load_item.cache[instance]
    if entry ~= nil and entry.wanted == wanted and t >= entry.at and (t - entry.at) < load_item.CACHE_TTL then
        -- The box is checked again once per frame: once someone takes it, it must not hold back the others.
        if entry.lowest_item == nil or entry.checked_at == t then
            return entry
        end
        if load_item.is_answer_good(instance, entry, bot) then
            entry.checked_at = t
            return entry
        end
    end
    local spares, loader_ids, search_failed = load_item.get_pick_spares(loader_item, loader_container, wanted, t)
    if search_failed then
        return nil
    end
    local answer = { at = t, checked_at = t, wanted = wanted, loader_ids = loader_ids }
    for i = 1, #spares do
        local spare = spares[i]
        local pct = load_item.read_spare_pct(spare)
        if pct ~= nil and (answer.lowest_pct == nil or pct < answer.lowest_pct)
            and load_item.is_spare_takeable(instance, spare, loader_ids, bot) then
            answer.lowest_pct = pct
            answer.lowest_item = spare
        end
    end
    load_item.store_cache(instance, t, answer)
    return answer
end

-- The game's search offers each item once per pass, so an item held back for a better box is not offered again when
-- that box is lost during the pass: the bot would find nothing and leave the loader alone for a while. Remember what
-- it was held back for; watch_held_back starts the search over when that is lost.
function load_item.remember_held_back(instance, answer, bot, t)
    local held = load_item.held_back[instance]
    if held == nil then
        if load_item.held_back_count >= load_item.CACHE_MAX then
            return
        end
        load_item.held_back_count = load_item.held_back_count + 1
        held = { restarts = 0 }
        load_item.held_back[instance] = held
    end
    if held.answer ~= nil and not is_same_entity(held.answer.lowest_item, answer.lowest_item) then
        held.is_lost = true
    end
    held.answer, held.bot, held.at = answer, bot, t
end

function load_item.drop_held_back(instance)
    if load_item.held_back[instance] ~= nil then
        load_item.held_back[instance] = nil
        load_item.held_back_count = load_item.held_back_count - 1
    end
end

-- Once per think, between two steps of the game's search.
function load_item.watch_held_back(t)
    local done = nil
    for instance, held in pairs(load_item.held_back) do
        local completed, abandoned = read_objective_flags(instance)
        local ok_target, target = pcall(function() return instance.targetItem end)
        if completed or abandoned or not ok_target or target ~= nil or t < held.at
            or (t - held.at) >= load_item.HELD_BACK_SECONDS then
            done = done or {}
            done[#done + 1] = instance
        elseif held.answer ~= nil and (held.is_lost or not load_item.is_answer_good(instance, held.answer, held.bot))
        then
            held.answer, held.is_lost = nil, false
            if held.restarts < load_item.MAX_RESTARTS then
                held.restarts = held.restarts + 1
                local ok_reset, err = pcall(function() instance.Reset() end)
                if not ok_reset then
                    report_error("AIObjectiveLoadItem.Reset", err, false)
                end
            end
        end
    end
    if done ~= nil then
        for i = 1, #done do
            load_item.drop_held_back(done[i])
        end
    end
end

function load_item.after_is_valid_containable_body(instance, ptable)
    if disabled_for_round or not is_ai_side() then
        return
    end
    if instance == nil or ptable == nil then
        return
    end
    if ptable.OriginalReturnValue ~= true or ptable.ReturnValue == false then
        return
    end
    local item = ptable["item"]
    if item == nil or is_entity_removed(item) then
        return
    end
    local bot = instance.character
    if bot == nil or bot.IsOnPlayerTeam ~= true then
        return
    end
    local loader_item = instance.Container
    local loader_container = instance.ItemContainer
    if loader_item == nil or loader_container == nil then
        return
    end
    local turret_item, wanted = load_item.find_picked_turret(loader_item, loader_container)
    if turret_item == nil or wanted == nil then
        return
    end
    local item_id = item_identifier(item)
    if item_id == wanted then
        local entity_id = read_entity_id(item)
        if entity_id ~= nil and logic.is_box_reserved(state, entity_id, nil) then
            return false
        end
        if load_item.is_held_by_bot(bot, item) then
            return
        end
        local current_target = load_item.read_target_item(instance)
        if current_target ~= nil and is_same_entity(item, current_target) then
            return
        end
        local t = now()
        local answer = load_item.get_pick_answer(instance, loader_item, loader_container, wanted, bot, t)
        if answer == nil or answer.lowest_item == nil or is_same_entity(item, answer.lowest_item) then
            return
        end
        local item_pct = read_item_condition_pct(item)
        if type(item_pct) == "number" and item_pct > answer.lowest_pct + load_item.LOWEST_PCT_TOLERANCE then
            load_item.remember_held_back(instance, answer, bot, t)
            return false
        end
        return
    end
    local t = now()
    local answer = load_item.get_pick_answer(instance, loader_item, loader_container, wanted, bot, t)
    if answer ~= nil and answer.lowest_item ~= nil then
        load_item.remember_held_back(instance, answer, bot, t)
        return false
    end
end

function load_item.after_is_valid_containable(instance, ptable)
    if load_item.reentrant then
        return
    end
    local start_real = read_real_clock_safe()
    local ret = load_item.after_is_valid_containable_body(instance, ptable)
    finish_slow_check("load items", start_real)
    if ret ~= nil then
        return ret
    end
end

function load_item.get_descriptor(type_name)
    local desc = LuaUserData.RegisterType(type_name)
    if desc == nil and type(_G.Descriptors) == "table" then
        desc = _G.Descriptors[type_name]
    end
    return desc
end

-- Registrations: a failure logs one line and switches swaps off until Lua restarts, leaving vanilla behaviour. After it
-- the swap hooks (is_swap_hook) are skipped, but clean-up and the console command still register, so that
-- `turretammo status` can show what failed. Optional registrations (is_optional) never disable swaps on failure.
local registrations = {
    {
        name = "register_move_item",
        register = function()
            LuaUserData.RegisterType(MOVE_ITEM_CLASS)
            move_item_ctor = LuaUserData.CreateStatic(MOVE_ITEM_CLASS)
            if move_item_ctor == nil then
                error("CreateStatic returned nil for " .. MOVE_ITEM_CLASS)
            end
        end,
    },
    {
        name = "register_objective_manager",
        register = function()
            LuaUserData.RegisterType(OBJECTIVE_MANAGER_CLASS)
            -- For Component (N5). Without it a swap cut off by a new order starts over instead of going on.
            local ok, err = pcall(LuaUserData.RegisterType, OPERATE_ITEM_CLASS)
            if not ok then
                log_line("cannot read operate orders, so a swap starts over after a new order: " .. tostring(err))
            end
        end,
    },
    {
        name = "stop",
        register = function()
            Hook.Add("stop", "turretammo.stop", guarded("stop", on_stop, false))
        end,
    },
    {
        name = "crew_ai_operate",
        is_swap_hook = true,
        register = function()
            Hook.Patch(
                "turretammo.crewaioperate.before",
                TURRET_CLASS,
                "CrewAIOperate",
                CREW_AI_OPERATE_TYPES,
                guarded("CrewAIOperate before", before_crew_ai_operate, true),
                Hook.HookMethodType.Before
            )
        end,
    },
    {
        name = "load_item",
        is_swap_hook = true,
        is_optional = true,
        fail_note = "Load Items steering is off",
        register = function()
            local load_desc = load_item.get_descriptor(load_item.CLASS)
            if load_desc == nil then
                error("could not get descriptor for " .. load_item.CLASS)
            end
            LuaUserData.MakePropertyAccessible(load_desc, "Container")
            LuaUserData.MakePropertyAccessible(load_desc, "ItemContainer")
            LuaUserData.MakeMethodAccessible(load_desc, "IsValidContainable")
            -- Private fields only: MakeFieldAccessible throws for a public one (such as character, readable as it is).
            pcall(LuaUserData.MakeFieldAccessible, load_desc, "targetItem")
            Hook.Patch(
                load_item.PATCH_ID,
                load_item.CLASS,
                "IsValidContainable",
                load_item.TYPES,
                guarded("AIObjectiveLoadItem.IsValidContainable", load_item.after_is_valid_containable, false),
                Hook.HookMethodType.After
            )
        end,
    },
    {
        name = "turret_target",
        is_swap_hook = true,
        is_optional = true,
        fail_note = "gunner railgun fill is off",
        register = function()
            local turret_desc = load_item.get_descriptor(TURRET_CLASS)
            if turret_desc == nil then
                error("could not get descriptor for " .. TURRET_CLASS)
            end
            LuaUserData.MakeFieldAccessible(turret_desc, "currentTarget")
            fill.target_field_ok = true
        end,
    },
    {
        name = "think",
        is_swap_hook = true,
        register = function()
            Hook.Add("think", "turretammo.think", guarded("think", on_think, true))
        end,
    },
    {
        name = "round_end",
        register = function()
            Hook.Add("roundEnd", "turretammo.roundend", guarded("roundEnd", on_round_end, false))
        end,
    },
    {
        name = "command",
        register = function()
            if Game.RemoveCommand ~= nil then
                pcall(Game.RemoveCommand, "turretammo")
            end
            Game.AddCommand("turretammo", USAGE, handle_command_guarded)
        end,
    },
}

for _, reg in ipairs(registrations) do
    if registration_failed and reg.is_swap_hook then
        patch_status[reg.name] = "skipped"
    else
        local ok, err = pcall(reg.register)
        if ok then
            patch_status[reg.name] = "on"
        else
            patch_status[reg.name] = "FAILED: " .. tostring(err)
            if reg.is_optional then
                log_line("could not register " .. reg.name .. ": " .. tostring(err)
                    .. "; " .. (reg.fail_note or "Load Items steering is off"))
            else
                registration_failed = true
                disabled_for_round = true
                log_line("could not register " .. reg.name .. ": " .. tostring(err) .. "; bot swaps are off")
            end
        end
    end
end

local function is_panel_round_started()
    local ok, started = pcall(function() return Game ~= nil and Game.RoundStarted == true end)
    return ok and started == true
end

-- H5: built once at load time; on_before_build_entries (and is_round_started) are set per call.
local scan_ops = {
    real_clock = get_real_clock,
    wall_clock = get_wall_clock,
    is_round_started = nil,
    get_main_sub = function()
        local sub = get_main_sub()
        if sub == nil then
            return nil, nil
        end
        return sub, read_entity_id(sub)
    end,
    get_sub_items_snapshot = function(sub)
        return sub.GetItems(false)
    end,
    is_removed = is_entity_removed,
    is_same_sub = function(item, sub)
        local ok, item_sub = pcall(function() return item.Submarine end)
        return ok and is_same_submarine(item_sub, sub)
    end,
    entity_id = read_entity_id,
    get_turret_component = function(item)
        return get_component(item, "Turret")
    end,
    is_railgun_rack = fill.is_railgun_rack,
    find_loader = function(turret_item)
        local loader_item, loader_container = find_loader(turret_item, nil)
        if loader_item == nil or loader_container == nil then
            return nil, nil, nil, nil, nil
        end
        return loader_item, loader_container, read_entity_id(loader_item),
            item_display_name(loader_item), loader_container.Capacity
    end,
    collect_turret_loader_ids = collect_turret_loader_ids,
    item_identifier_and_prefab = read_item_id_and_prefab,
    -- Panel accept check uses the ItemPrefab overload (cached per identifier); Send re-checks the real item.
    can_loader_contain_prefab = function(loader_container, prefab, identifier)
        local target = prefab ~= nil and prefab or find_item_prefab(identifier)
        return can_loader_contain(loader_container, target)
    end,
    item_condition = read_item_condition,
    is_in_turret_loader = is_in_turret_loader,
    prefab_display_name = function(item, prefab, identifier)
        return read_prefab_name(prefab) or item_prefab_display_name(item) or prefab_display_name(identifier)
    end,
    on_before_build_entries = nil,
    collect_player_bots = collect_player_bots,
    build_turret_entry = function(index, rec, aboard_info, bots_raw)
        return build_turret_list_entry(
            index,
            rec.item,
            rec.turret_comp,
            rec.loader_item,
            rec.loader_container,
            rec.loader_name,
            rec.capacity,
            aboard_info,
            bots_raw,
            now()
        )
    end,
}

-- H7, L1 & L2: core think steps the shared scan for requests from waiting gunners, the round-start scan, and Load
-- Items helpers, with no before-build callback and without depending on Game.RoundStarted reading true on a server.
-- Caught errors are rate-limited, drop the pass, start the 30 s direct-search fallback (L1), and return state "error"
-- so a same-frame panel step sees it (L2).
step_core_scan = function()
    scan_ops.is_round_started = nil
    scan_ops.on_before_build_entries = nil
    local ok, res = pcall(scan.step, panel_scan, scan_ops)
    if not ok then
        scan.pause(panel_scan)
        gunner_scan_requested = false
        local ok_w, wall_t = pcall(get_wall_clock)
        if ok_w and type(wall_t) == "number" then
            core_scan_failed_at = wall_t
        end
        report_error("core_scan", res, false)
        return { state = "error", error = tostring(res) }
    end
    if type(res) == "table" and (res.completed == true or res.state == "error") then
        gunner_scan_requested = false
    end
    return res
end

local function api_panel_step(on_before_build_entries)
    panel_stepping = true
    local frame = get_wall_clock()
    local prev, has_core_stepped = core_step_result, core_step_frame == frame
    core_step_frame = nil
    core_step_result = nil
    if has_core_stepped then
        if type(prev) == "table" and prev.completed == true and prev.data ~= nil then
            if type(on_before_build_entries) == "function" then
                on_before_build_entries()
            end
            return {
                state = "ready",
                did_work = false,
                completed = true,
                data = prev.data,
                items_in_pass = prev.items_in_pass,
            }
        end
        return {
            state = type(prev) == "table" and prev.state or "working",
            did_work = false,
            completed = false,
            items_in_pass = type(prev) == "table" and prev.items_in_pass or panel_scan.last_pass_items,
            error = type(prev) == "table" and prev.error or nil,
        }
    end
    panel_step_frame = frame
    scan_ops.is_round_started = is_panel_round_started
    scan_ops.on_before_build_entries = on_before_build_entries
    local ok, res = pcall(scan.step, panel_scan, scan_ops)
    scan_ops.on_before_build_entries = nil
    if not ok then
        error(res, 0)
    end
    if type(res) == "table" and (res.completed == true or res.state == "error") then
        gunner_scan_requested = false
    end
    return res
end

local function api_panel_snapshot()
    local sub = get_main_sub()
    if sub == nil then
        return false, "no main submarine loaded"
    end
    local sub_id = read_entity_id(sub)
    local pub = scan.get_published(panel_scan, sub_id)
    return true, pub
end

local function api_panel_pause()
    -- The frame marks stay: the panel may open or close in a frame whose one scan step is already used.
    panel_stepping = false
    -- H7: closing the panel during a gunner's request must not lose the request or drop its scan.
    if not gunner_scan_requested then
        scan.pause(panel_scan)
    end
end

-- F5 & H1: refresh a single cached turret row (and live bots) after a panel click using the last published counts.
local function api_panel_refresh_row(turret_id)
    local sub = get_main_sub()
    if sub == nil then
        return false, "no main submarine loaded"
    end
    local sub_id = read_entity_id(sub)
    local pub = scan.get_published(panel_scan, sub_id)
    if pub == nil then
        return true, nil
    end
    local bots_raw = collect_player_bots()
    local bot_list = {}
    local b_count = 0
    for _, bot_entry in ipairs(bots_raw) do
        b_count = b_count + 1
        bot_list[b_count] = { id = bot_entry.id, name = bot_entry.name }
    end
    local entry = nil
    if turret_id ~= nil then
        local rec = scan.get_cached_turret(panel_scan, turret_id, sub_id)
        -- The turret cache can be newer than the published rows: find the row by turret id, not by cached index.
        local row_idx = nil
        for i, row in ipairs(pub.turrets) do
            if row.turret_id == turret_id then
                row_idx = i
                break
            end
        end
        if row_idx ~= nil and rec ~= nil and rec.item ~= nil and not is_entity_removed(rec.item)
            and is_same_submarine(rec.item.Submarine, sub) then
            local aboard_info = rec.loader_id ~= nil and pub.aboard_by_loader_id[rec.loader_id] or nil
            entry = build_turret_list_entry(
                row_idx,
                rec.item,
                rec.turret_comp,
                rec.loader_item,
                rec.loader_container,
                rec.loader_name,
                rec.capacity,
                aboard_info,
                bots_raw,
                now()
            )
        end
    end
    return true, scan.replace_row(panel_scan, turret_id, entry, bot_list)
end

TurretAmmoOrders = {
    version = VERSION,
    clock = os.clock,
    set = api_set,
    clear = api_clear,
    set_load_mode = fill.api_set_load_mode,
    toggle_type = api_toggle_type,
    announce_orders = api_announce_orders,
    send = api_send,
    list_data = api_list_data,
    status_data = api_status_data,
    panel_step = api_panel_step,
    panel_snapshot = api_panel_snapshot,
    panel_pause = api_panel_pause,
    panel_refresh_row = api_panel_refresh_row,
}

log_line("loaded (v" .. VERSION .. ")" .. (registration_failed and ", bot swaps are off" or ""))
