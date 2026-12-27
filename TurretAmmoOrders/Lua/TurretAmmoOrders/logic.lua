-- Pure decision logic for Turret Ammo Orders (no game globals).
-- Target: Lua 5.2 semantics (MoonSharp and PUC-Rio Lua 5.4).

local M = {}

M.TAG_PREFIX = "ammowant:"
M.LOAD_MODE_PREFIX = "ammoload:"
M.LOAD_MODE_FILL = "fill"
M.LOAD_MODE_ONE = "one"
M.LOAD_MODE_ONE_TAG = "ammoload:one"
M.CACHE_TTL = 1.0
M.NO_CANDIDATE_CACHE_TTL = 5.0
M.SWAP_TIMEOUT = 60.0
M.BACKOFF_SECONDS = 30.0
M.TOPUP_WAIT_SECONDS = 30.0
M.BOX_EXCLUSION_SECONDS = 180.0
-- O1: how often a manned turret's loader is read for callouts, how long its last type is remembered while no bot
-- mans it, and how long a callout waits for a fresh count of the boxes aboard.
M.CALLOUT_INTERVAL = 1.0
M.CALLOUT_MEMORY_SECONDS = 120.0
M.CALLOUT_WAIT_SECONDS = 15.0
M.CALLOUT_MAX_TYPES = 16
M.ERROR_INTERVAL = 10.0
M.MAX_EVENTS = 10

function M.trim(text)
    if type(text) ~= "string" then
        return ""
    end
    return (string.gsub(text, "^%s*(.-)%s*$", "%1"))
end

function M.normalize_identifier(identifier)
    if type(identifier) ~= "string" then
        return nil
    end
    local trimmed = M.trim(identifier)
    if trimmed == "" then
        return nil
    end
    return string.lower(trimmed)
end

-- Rule R1: one item tag on the turret item, "ammowant:<ammo prefab identifier>".
function M.make_want_tag(identifier)
    local normalized = M.normalize_identifier(identifier)
    if normalized == nil then
        return nil
    end
    if string.find(normalized, "[,%s]") ~= nil then
        return nil
    end
    return M.TAG_PREFIX .. normalized
end

function M.parse_want_tag(tag)
    if type(tag) ~= "string" then
        return nil
    end
    local trimmed = M.trim(tag)
    local prefix_len = #M.TAG_PREFIX
    if string.lower(string.sub(trimmed, 1, prefix_len)) ~= M.TAG_PREFIX then
        return nil
    end
    local rest = M.normalize_identifier(string.sub(trimmed, prefix_len + 1))
    if rest == nil or string.find(rest, "[,%s]") ~= nil then
        return nil
    end
    return rest
end

function M.split_tags(tag_string)
    local out = {}
    if type(tag_string) ~= "string" or tag_string == "" then
        return out
    end
    local count = 0
    for token in string.gmatch(tag_string, "[^,]+") do
        local trimmed = M.trim(token)
        if trimmed ~= "" then
            count = count + 1
            out[count] = trimmed
        end
    end
    return out
end

function M.get_wanted_from_tags(tags)
    local list = type(tags) == "string" and M.split_tags(tags) or tags
    if type(list) ~= "table" then
        return nil
    end
    for _, tag in ipairs(list) do
        local parsed = M.parse_want_tag(tag)
        if parsed ~= nil then
            return parsed
        end
    end
    return nil
end

-- Replaces all existing ammowant:* tags with at most one new tag (or removes them when new_identifier is nil).
-- Returns: new_tags, removed_tags, added_tag.
function M.replace_wanted_in_tags(tags, new_identifier)
    local list = type(tags) == "string" and M.split_tags(tags) or (tags or {})
    local added_tag = nil
    if new_identifier ~= nil then
        added_tag = M.make_want_tag(new_identifier)
        if added_tag == nil then
            return nil, nil, nil
        end
    end
    local kept = {}
    local kept_count = 0
    local removed = {}
    local removed_count = 0
    local seen = {}
    for _, raw in ipairs(list) do
        local tag = M.trim(tostring(raw))
        if tag ~= "" then
            if M.parse_want_tag(tag) ~= nil then
                removed_count = removed_count + 1
                removed[removed_count] = tag
            else
                local low = string.lower(tag)
                if not seen[low] then
                    seen[low] = true
                    kept_count = kept_count + 1
                    kept[kept_count] = tag
                end
            end
        end
    end
    if added_tag ~= nil then
        kept_count = kept_count + 1
        kept[kept_count] = added_tag
    end
    return kept, removed, added_tag
end

function M.normalize_load_mode(mode)
    local norm = M.normalize_identifier(mode)
    if norm == M.LOAD_MODE_FILL or norm == M.LOAD_MODE_ONE then
        return norm
    end
    return nil
end

function M.parse_load_mode_tag(tag)
    if type(tag) ~= "string" then
        return nil
    end
    local trimmed = M.trim(tag)
    local prefix_len = #M.LOAD_MODE_PREFIX
    if string.lower(string.sub(trimmed, 1, prefix_len)) ~= M.LOAD_MODE_PREFIX then
        return nil
    end
    local rest = M.normalize_identifier(string.sub(trimmed, prefix_len + 1))
    if rest == nil or string.find(rest, "[,%s]") ~= nil then
        return nil
    end
    return rest
end

function M.get_load_mode_from_tags(tags)
    local list = type(tags) == "string" and M.split_tags(tags) or tags
    if type(list) ~= "table" then
        return M.LOAD_MODE_FILL
    end
    for _, tag in ipairs(list) do
        if M.parse_load_mode_tag(tag) == M.LOAD_MODE_ONE then
            return M.LOAD_MODE_ONE
        end
    end
    return M.LOAD_MODE_FILL
end

-- Replaces all existing ammoload:* tags: writes ammoload:one for "one", writes no tag for "fill".
-- Preserves ammowant:* and all other tags. Returns: new_tags, removed_tags, added_tag.
function M.replace_load_mode_in_tags(tags, mode)
    local norm = M.normalize_load_mode(mode)
    if norm == nil then
        return nil, nil, nil
    end
    local list = type(tags) == "string" and M.split_tags(tags) or (tags or {})
    local added_tag = norm == M.LOAD_MODE_ONE and M.LOAD_MODE_ONE_TAG or nil
    local kept = {}
    local kept_count = 0
    local removed = {}
    local removed_count = 0
    local seen = {}
    for _, raw in ipairs(list) do
        local tag = M.trim(tostring(raw))
        if tag ~= "" then
            if M.parse_load_mode_tag(tag) ~= nil then
                removed_count = removed_count + 1
                removed[removed_count] = tag
            else
                local low = string.lower(tag)
                if not seen[low] then
                    seen[low] = true
                    kept_count = kept_count + 1
                    kept[kept_count] = tag
                end
            end
        end
    end
    if added_tag ~= nil then
        kept_count = kept_count + 1
        kept[kept_count] = added_tag
    end
    return kept, removed, added_tag
end

function M.first_usable_item(contained_items)
    if type(contained_items) ~= "table" then
        return nil
    end
    for _, item in ipairs(contained_items) do
        if item ~= nil and type(item.condition) == "number" and item.condition > 0 then
            return item
        end
    end
    return nil
end

-- Behaviour 7: store the replaced box only when it still has Condition > 0 (empty boxes are dropped).
function M.has_usable_item_to_store(contained_items)
    return M.first_usable_item(contained_items) ~= nil
end

-- Should the bot store what the game takes out to make room? A refill loader may fill up while the bot is on its
-- way, after this is decided, so there the answer is always yes; a single-slot loader is judged by what it holds now.
function M.should_store_removed(is_refill, contained_items)
    return is_refill == true or M.has_usable_item_to_store(contained_items)
end

-- True when the next shell (the item in the lowest occupied slot, whatever its condition) is a usable shell of
-- wanted_id.
function M.is_next_shell_wanted(wanted_id, contained_items)
    local wanted = M.normalize_identifier(wanted_id)
    if wanted == nil or type(contained_items) ~= "table" then
        return false
    end
    local first = contained_items[1]
    if type(first) ~= "table" then
        return false
    end
    return type(first.condition) == "number" and first.condition > 0
        and M.normalize_identifier(first.identifier) == wanted
end

function M.count_usable_wanted(wanted_id, contained_items)
    local wanted = M.normalize_identifier(wanted_id)
    if wanted == nil or type(contained_items) ~= "table" then
        return 0
    end
    local count = 0
    for _, item in ipairs(contained_items) do
        if item ~= nil and type(item.condition) == "number" and item.condition > 0
            and M.normalize_identifier(item.identifier) == wanted then
            count = count + 1
        end
    end
    return count
end

function M.has_wanted_loaded(wanted_id, contained_items)
    return M.count_usable_wanted(wanted_id, contained_items) > 0
end

-- S1: the usable (Condition > 0) items of a loader grouped by type, in the order the types first appear, so the type
-- the loader fires first comes first: { { identifier, name, count, condition_pct }, ... }. condition_pct is the best
-- one of the type.
function M.group_loaded_items(contained_items)
    local groups = {}
    local by_id = {}
    local count = 0
    if type(contained_items) ~= "table" then
        return groups
    end
    for _, item in ipairs(contained_items) do
        if type(item) == "table" and type(item.condition) == "number" and item.condition > 0 then
            local id = M.normalize_identifier(item.identifier)
            if id ~= nil then
                local pct = type(item.condition_pct) == "number" and item.condition_pct or item.condition
                local group = by_id[id]
                if group == nil then
                    count = count + 1
                    group = { identifier = id, name = item.name, count = 0, condition_pct = pct }
                    by_id[id] = group
                    groups[count] = group
                elseif pct > group.condition_pct then
                    group.condition_pct = pct
                end
                group.count = group.count + 1
            end
        end
    end
    return groups
end

-- Loader modes:
--   "single": one slot; a box other than the chosen one is swapped out straight away.
--   "refill": a multi-slot railgun loader. The choice is swapped in as the next shot: reordered from inside the loader
--             when present, or fetched at once (one shell per trip) when absent.
--   "multi":  any other multi-slot loader; left alone.
-- A loader is a railgun loader when it carries the tag railgunammosource (the caller reads it); every other vanilla
-- loader has one slot.
M.LOADER_SINGLE = "single"
M.LOADER_REFILL = "refill"
M.LOADER_MULTI = "multi"

function M.loader_mode(loader_capacity, is_railgun_loader)
    if type(loader_capacity) ~= "number" or loader_capacity < 1 then
        return nil
    end
    if loader_capacity == 1 then
        return M.LOADER_SINGLE
    end
    if is_railgun_loader == true then
        return M.LOADER_REFILL
    end
    return M.LOADER_MULTI
end

-- Does the mod act on a loader of this mode? ("multi" loaders are left alone.)
function M.is_loader_mode_acted_on(mode)
    return mode == M.LOADER_SINGLE or mode == M.LOADER_REFILL
end

-- Pre-search fetch check: wanted set, and
--   single:          no usable contained item of the wanted identifier;
--   refill (one):    no usable contained item of the wanted identifier (reordered in place when present);
--   refill (fill):   fewer usable contained items of the wanted identifier than Capacity ("mismatch" when 0,
--                    "top_up" when at least 1 is loaded but not full);
--   multi:           never.
-- loader_mode is optional: without it a loader with more than one slot counts as "multi".
-- load_mode is optional for refill loaders and defaults to "fill".
function M.is_loader_mismatched(wanted_id, loader_capacity, contained_items, loader_mode, load_mode)
    local wanted = M.normalize_identifier(wanted_id)
    if wanted == nil then
        return false, "no_want"
    end
    if type(loader_capacity) ~= "number" or loader_capacity < 1 then
        return false, "invalid_capacity"
    end
    local mode = loader_mode or M.loader_mode(loader_capacity, false)
    if mode == M.LOADER_MULTI then
        return false, "multi_slot"
    end
    if mode == M.LOADER_REFILL then
        local usable_wanted = M.count_usable_wanted(wanted, contained_items)
        if usable_wanted == 0 then
            return true, "mismatch"
        end
        if load_mode == M.LOAD_MODE_ONE then
            return false, "already_loaded"
        end
        if usable_wanted >= loader_capacity then
            return false, "already_loaded"
        end
        return true, "top_up"
    end
    if M.has_wanted_loaded(wanted, contained_items) then
        return false, "already_loaded"
    end
    return true, "mismatch"
end

-- Behaviour 4: candidate filter.
function M.is_candidate_eligible(box, wanted_id)
    if type(box) ~= "table" then
        return false
    end
    local wanted = M.normalize_identifier(wanted_id)
    if wanted == nil then
        return false
    end
    if box.removed == true then
        return false
    end
    if M.normalize_identifier(box.identifier) ~= wanted then
        return false
    end
    if type(box.condition) ~= "number" or box.condition <= 0 then
        return false
    end
    if type(box.condition_pct) == "number" and box.condition_pct <= 0 then
        return false
    end
    if box.same_submarine ~= true then
        return false
    end
    if box.can_be_contained ~= true then
        return false
    end
    if box.ignored_by_ai == true then
        return false
    end
    if box.in_turret_loader == true then
        return false
    end
    if box.in_other_character_inventory == true then
        return false
    end
    if box.reserved_by_other_turret == true then
        return false
    end
    if box.excluded_for_turret == true then
        return false
    end
    return true
end

local function distance_sq(ax, ay, bx, by)
    if type(ax) ~= "number" or type(ay) ~= "number" or type(bx) ~= "number" or type(by) ~= "number" then
        return math.huge
    end
    local dx = ax - bx
    local dy = ay - by
    return dx * dx + dy * dy
end

-- Behaviour 4: choose lowest condition percentage above 0 (falling back to Condition), then nearest to the loader,
-- then lowest id as tie-breaker.
function M.choose_candidate(candidates, wanted_id, loader_x, loader_y)
    if type(candidates) ~= "table" then
        return nil
    end
    local best = nil
    local best_pct = math.huge
    local best_dist = math.huge
    for _, box in ipairs(candidates) do
        if M.is_candidate_eligible(box, wanted_id) then
            local pct = type(box.condition_pct) == "number" and box.condition_pct or box.condition
            local dist = distance_sq(box.x, box.y, loader_x, loader_y)
            if best == nil then
                best = box
                best_pct = pct
                best_dist = dist
            elseif pct < best_pct then
                best = box
                best_pct = pct
                best_dist = dist
            elseif pct == best_pct then
                if dist < best_dist then
                    best = box
                    best_dist = dist
                elseif dist == best_dist and type(box.id) == "number" and type(best.id) == "number"
                    and box.id < best.id then
                    best = box
                    best_dist = dist
                end
            end
        end
    end
    return best
end

-- Full needs-swap decision (pure logic).
function M.is_swap_needed(wanted_id, loader_capacity, contained_items, candidate, loader_mode, load_mode)
    local mismatched, reason = M.is_loader_mismatched(
        wanted_id, loader_capacity, contained_items, loader_mode, load_mode
    )
    if not mismatched then
        return false, reason
    end
    if candidate == nil then
        return false, "no_candidate"
    end
    if reason == "top_up" then
        return true, "needs_top_up"
    end
    return true, "needs_swap"
end

-- O1: remembers every ammo type that has been first in each loader of a manned turret (per loader, so two gunners
-- sharing one call out once; bounded per loader by CALLOUT_MAX_TYPES). Returns the loader's record once a remembered
-- type is no longer usable anywhere in the loader and another usable type is first
-- (record.id, record.name, record.change = { id, name, at, wall }); the caller then checks the boxes aboard and calls
-- M.finish_ammo_change.
local function track_callout_type(rec, id, name)
    local existing = rec.types[id]
    if existing ~= nil then
        if name ~= nil then
            existing.name = name
        end
        existing.change = nil
        rec.seq = rec.seq + 1
        existing.order = rec.seq
        return
    end
    if rec.type_count >= M.CALLOUT_MAX_TYPES then
        local oldest_id, oldest_order = nil, math.huge
        for tid, entry in pairs(rec.types) do
            if entry.order < oldest_order then
                oldest_order = entry.order
                oldest_id = tid
            end
        end
        if oldest_id ~= nil then
            rec.types[oldest_id] = nil
            rec.type_count = rec.type_count - 1
        end
    end
    rec.seq = rec.seq + 1
    rec.type_count = rec.type_count + 1
    rec.types[id] = { id = id, name = name, order = rec.seq, change = nil }
end

function M.observe_loaded_ammo(memory, loader_id, contained, now, wall)
    local rec = memory[loader_id]
    if rec ~= nil and (now < rec.seen_at or now - rec.seen_at > M.CALLOUT_MEMORY_SECONDS) then
        rec = nil
    end
    local shown = M.first_usable_item(contained)
    local shown_id = shown ~= nil and M.normalize_identifier(shown.identifier) or nil
    local shown_name = shown ~= nil and shown.name or nil
    if rec == nil then
        rec = { seen_at = now, types = {}, type_count = 0, seq = 0, id = nil, name = nil, change = nil }
        if shown_id ~= nil then
            track_callout_type(rec, shown_id, shown_name)
        end
        memory[loader_id] = rec
        return nil
    end
    rec.seen_at = now
    if shown_id == nil then
        return nil
    end
    track_callout_type(rec, shown_id, shown_name)
    local chosen = nil
    for tid, entry in pairs(rec.types) do
        if M.has_wanted_loaded(tid, contained) then
            entry.change = nil
        else
            if entry.change == nil or entry.change.id ~= shown_id then
                entry.change = { id = shown_id, name = shown_name, at = now, wall = wall }
            end
            if chosen == nil or entry.order < chosen.order then
                chosen = entry
            end
        end
    end
    if chosen ~= nil then
        rec.id = chosen.id
        rec.name = chosen.name
        rec.change = chosen.change
        return rec
    end
    rec.id = nil
    rec.name = nil
    rec.change = nil
    return nil
end

function M.finish_ammo_change(rec)
    if rec == nil then
        return
    end
    if rec.id ~= nil and rec.types ~= nil and rec.types[rec.id] ~= nil then
        rec.types[rec.id] = nil
        rec.type_count = rec.type_count - 1
    end
    rec.id = nil
    rec.name = nil
    rec.change = nil
end

-- Fills [old] and [new] in a callout line; the names are inserted as plain text.
function M.callout_text(template, old_name, new_name)
    local names = { old = old_name, new = new_name }
    return (string.gsub(template, "%[(%a+)%]", names))
end

-- Another mod can stop bots from loading nuclear ammo, and the game gives no reason when a bot gives up.
M.NUCLEAR_HINT = 'Nuclear ammo not loaded: check "Bots load nuclear ammo" in Kubek\'s Advanced AI (if you use it)'

function M.is_nuclear_name(identifier)
    local id = M.normalize_identifier(identifier)
    return id ~= nil and (string.find(id, "nuclear", 1, true) ~= nil or string.find(id, "nuke", 1, true) ~= nil)
end

-- Per-round state (cache, pending swaps, back-offs, top-up waits, abandoned-box exclusions, last 10 events).
function M.new_state()
    return {
        cache = {},
        pending = {},
        backoffs = {},
        topup_waits = {},
        excluded_boxes = {},
        nuclear_failures = {}, -- turret id -> nuclear ammo a bot gave up loading; cleared by the turret's next swap
        events = {},
    }
end

function M.get_cached_decision(state, turret_id, bot_id, now)
    local by_bot = state.cache[turret_id]
    if by_bot == nil then
        return nil
    end
    local entry = by_bot[bot_id or 0]
    if entry == nil then
        return nil
    end
    local ttl = entry.ttl or M.CACHE_TTL
    if now >= entry.at and (now - entry.at) < ttl then
        return entry
    end
    return nil
end

function M.set_cached_decision(state, turret_id, bot_id, now, decision)
    local ttl = decision.ttl
    if ttl == nil then
        ttl = (decision.reason == "no_candidate") and M.NO_CANDIDATE_CACHE_TTL or M.CACHE_TTL
    end
    local by_bot = state.cache[turret_id]
    if by_bot == nil then
        by_bot = {}
        state.cache[turret_id] = by_bot
    end
    by_bot[bot_id or 0] = {
        at = now,
        ttl = ttl,
        needs = decision.needs == true,
        reason = decision.reason,
        wanted = decision.wanted,
        box = decision.box,
        loader_item = decision.loader_item,
        loader_container = decision.loader_container,
        loader_ids = decision.loader_ids,
        is_refill = decision.is_refill == true,
        load_mode = decision.load_mode,
        is_top_up = decision.is_top_up == true,
        watch_container = decision.watch_container,
    }
end

function M.invalidate_cache(state, turret_id, bot_id)
    if turret_id == nil then
        state.cache = {}
    elseif bot_id ~= nil then
        if state.cache[turret_id] ~= nil then
            state.cache[turret_id][bot_id] = nil
        end
    else
        state.cache[turret_id] = nil
    end
end

function M.has_pending_swap(state, turret_id)
    return state.pending[turret_id] ~= nil
end

function M.start_pending_swap(state, turret_id, now, info)
    state.pending[turret_id] = {
        started_at = now,
        turret_id = turret_id,
        turret_name = info.turret_name,
        wanted = info.wanted,
        bot_id = info.bot_id,
        bot_name = info.bot_name,
        bot = info.bot,
        box = info.box,
        box_id = info.box_id,
        via = info.via,
        objective = info.objective,
        parent_objective = info.parent_objective,
        objective_manager = info.objective_manager,
        turret_item = info.turret_item,
        loader_item = info.loader_item,
        is_refill = info.is_refill == true,
        is_top_up = info.is_top_up == true,
        source_container_item = info.source_container_item,
        before_items = info.before_items,
    }
end

function M.clear_pending_swap(state, turret_id)
    state.pending[turret_id] = nil
end

function M.is_box_reserved(state, box_id, exclude_turret_id)
    if type(state) ~= "table" or type(state.pending) ~= "table" or box_id == nil then
        return false
    end
    for turret_id, entry in pairs(state.pending) do
        if turret_id ~= exclude_turret_id and entry ~= nil and entry.box_id == box_id then
            return true
        end
    end
    return false
end

function M.find_pending_for_bot(state, bot_id, bot_name, exclude_turret_id)
    if type(state) ~= "table" or type(state.pending) ~= "table" then
        return nil
    end
    local norm_name = M.normalize_identifier(bot_name)
    for turret_id, entry in pairs(state.pending) do
        if turret_id ~= exclude_turret_id and entry ~= nil then
            if bot_id ~= nil and entry.bot_id ~= nil then
                if entry.bot_id == bot_id then
                    return entry
                end
            elseif norm_name ~= nil and M.normalize_identifier(entry.bot_name) == norm_name then
                return entry
            end
        end
    end
    return nil
end

function M.is_backed_off(state, turret_id, now)
    local until_time = state.backoffs[turret_id]
    if until_time == nil then
        return false, 0
    end
    if now < until_time then
        return true, until_time - now
    end
    state.backoffs[turret_id] = nil
    return false, 0
end

function M.set_backoff(state, turret_id, now, duration)
    state.backoffs[turret_id] = now + (duration or M.BACKOFF_SECONDS)
end

function M.clear_backoff(state, turret_id)
    state.backoffs[turret_id] = nil
end

function M.is_topup_waiting(state, turret_id, now)
    if type(state) ~= "table" or type(state.topup_waits) ~= "table" then
        return false, 0
    end
    local until_time = state.topup_waits[turret_id]
    if until_time == nil then
        return false, 0
    end
    if now < until_time then
        return true, until_time - now
    end
    state.topup_waits[turret_id] = nil
    return false, 0
end

function M.set_topup_wait(state, turret_id, now, duration)
    if type(state) ~= "table" then
        return
    end
    if state.topup_waits == nil then
        state.topup_waits = {}
    end
    state.topup_waits[turret_id] = now + (duration or M.TOPUP_WAIT_SECONDS)
end

function M.clear_topup_wait(state, turret_id)
    if type(state) ~= "table" or type(state.topup_waits) ~= "table" then
        return
    end
    state.topup_waits[turret_id] = nil
end

function M.exclude_box(state, turret_id, box_id, now, duration)
    if type(state) ~= "table" or turret_id == nil or box_id == nil then
        return
    end
    if state.excluded_boxes == nil then
        state.excluded_boxes = {}
    end
    local map = state.excluded_boxes[turret_id]
    if map == nil then
        map = {}
        state.excluded_boxes[turret_id] = map
    end
    map[box_id] = now + (duration or M.BOX_EXCLUSION_SECONDS)
end

function M.is_box_excluded(state, turret_id, box_id, now)
    if type(state) ~= "table" or type(state.excluded_boxes) ~= "table"
        or turret_id == nil or box_id == nil then
        return false
    end
    local map = state.excluded_boxes[turret_id]
    if map == nil then
        return false
    end
    local until_time = map[box_id]
    if until_time == nil then
        return false
    end
    if now < until_time then
        return true
    end
    map[box_id] = nil
    if next(map) == nil then
        state.excluded_boxes[turret_id] = nil
    end
    return false
end

-- Seconds until the first of these boxes may be tried again for this turret, or 0 when one of them already may be
-- (or there are none). read_id(box) returns a box's entity id.
function M.seconds_until_box_allowed(state, turret_id, boxes, read_id, now)
    local map = type(state.excluded_boxes) == "table" and state.excluded_boxes[turret_id] or nil
    if map == nil or boxes == nil then
        return 0
    end
    local soonest = nil
    for _, box in ipairs(boxes) do
        local until_time = map[read_id(box)]
        if until_time == nil or until_time <= now then
            return 0
        end
        if soonest == nil or until_time < soonest then
            soonest = until_time
        end
    end
    return soonest ~= nil and soonest - now or 0
end

function M.clear_box_exclusions(state, turret_id)
    if type(state) ~= "table" or type(state.excluded_boxes) ~= "table" then
        return
    end
    if turret_id ~= nil then
        state.excluded_boxes[turret_id] = nil
    else
        state.excluded_boxes = {}
    end
end

-- Classifies one pending swap without mutating state.
-- Returns: "none"|"completed"|"completed_lost"|"externally_satisfied"|"interrupted"|"abandoned"|"timeout"|"pending".
-- For a top-up trip (entry.is_top_up == true), completion requires its own shell in the loader
-- (own_shell_in_loader) and early satisfaction requires every slot to hold a usable shell of the choice
-- (loader_full_of_wanted); loader_has_wanted alone does not end a top-up.
function M.classify_pending_swap(
    entry, now, loader_has_wanted, obj_completed, obj_abandoned, is_attached, bot_alive,
    own_shell_in_loader, loader_full_of_wanted
)
    if entry == nil then
        return "none"
    end
    if entry.is_top_up == true then
        if obj_completed == true then
            if own_shell_in_loader == true then
                return "completed"
            end
            if loader_full_of_wanted == true then
                return "externally_satisfied"
            end
            return "completed_lost"
        end
        if own_shell_in_loader == true then
            return "completed"
        end
        if loader_full_of_wanted == true then
            return "externally_satisfied"
        end
        if bot_alive == false then
            return "interrupted"
        end
        if obj_abandoned == true then
            return "abandoned"
        end
        if is_attached == false then
            return "interrupted"
        end
        if (now - entry.started_at) >= M.SWAP_TIMEOUT then
            return "timeout"
        end
        return "pending"
    end
    if obj_completed == true then
        if loader_has_wanted == true then
            return "completed"
        end
        return "completed_lost"
    end
    if loader_has_wanted == true then
        return "externally_satisfied"
    end
    if bot_alive == false then
        return "interrupted"
    end
    if obj_abandoned == true then
        return "abandoned"
    end
    if is_attached == false then
        return "interrupted"
    end
    if (now - entry.started_at) >= M.SWAP_TIMEOUT then
        return "timeout"
    end
    return "pending"
end

-- Polls one pending swap and updates state on completion, loss, satisfaction, interrupt, abandon, or 60 s timeout.
function M.poll_pending_swap(
    state, turret_id, now, loader_has_wanted, obj_completed, obj_abandoned, is_attached, bot_alive
)
    local entry = state.pending[turret_id]
    local outcome = M.classify_pending_swap(
        entry, now, loader_has_wanted, obj_completed, obj_abandoned, is_attached, bot_alive
    )
    if outcome == "none" or outcome == "pending" then
        return outcome, entry
    end
    state.pending[turret_id] = nil
    state.cache[turret_id] = nil
    if outcome == "abandoned" or outcome == "timeout" then
        M.set_backoff(state, turret_id, now, M.BACKOFF_SECONDS)
        M.exclude_box(state, turret_id, entry.box_id, now, M.BOX_EXCLUSION_SECONDS)
    end
    return outcome, entry
end

function M.record_event(state, now, kind, message)
    local events = state.events
    events[#events + 1] = {
        at = now,
        kind = kind,
        message = message,
    }
    while #events > M.MAX_EVENTS do
        table.remove(events, 1)
    end
end

-- Rate-limited error reporting (Hold Fire pattern).
function M.is_report_due(error_times, key, now, interval)
    local wait = interval or M.ERROR_INTERVAL
    local last = error_times[key]
    if last ~= nil and now >= last and (now - last) < wait then
        return false
    end
    error_times[key] = now
    return true
end

local function parse_positive_int(text)
    if type(text) ~= "string" then
        return nil
    end
    local trimmed = M.trim(text)
    if not string.match(trimmed, "^%d+$") then
        return nil
    end
    local n = tonumber(trimmed)
    if n == nil or n < 1 then
        return nil
    end
    return n
end

-- Behaviour 6 & 9: console command parser.
function M.parse_command(tokens)
    if type(tokens) ~= "table" or #tokens == 0 then
        return { cmd = "help" }
    end
    local cleaned = {}
    local count = 0
    for _, raw in ipairs(tokens) do
        local s = M.trim(tostring(raw))
        if s ~= "" then
            count = count + 1
            cleaned[count] = s
        end
    end
    if count == 0 then
        return { cmd = "help" }
    end
    local sub = string.lower(cleaned[1])
    if sub == "list" then
        if count ~= 1 then
            return { cmd = "error", message = "usage: turretammo list" }
        end
        return { cmd = "list" }
    elseif sub == "status" then
        if count ~= 1 then
            return { cmd = "error", message = "usage: turretammo status" }
        end
        return { cmd = "status" }
    elseif sub == "help" then
        return { cmd = "help" }
    elseif sub == "set" then
        if count ~= 3 then
            return { cmd = "error", message = "usage: turretammo set <index> <identifier>" }
        end
        local index = parse_positive_int(cleaned[2])
        if index == nil then
            return { cmd = "error", message = "invalid turret index: " .. cleaned[2] }
        end
        local identifier = M.normalize_identifier(cleaned[3])
        if identifier == nil or M.make_want_tag(identifier) == nil then
            return { cmd = "error", message = "invalid ammo identifier: " .. cleaned[3] }
        end
        return { cmd = "set", index = index, identifier = identifier }
    elseif sub == "clear" then
        if count ~= 2 then
            return { cmd = "error", message = "usage: turretammo clear <index|all>" }
        end
        if string.lower(cleaned[2]) == "all" then
            return { cmd = "clear", all = true }
        end
        local index = parse_positive_int(cleaned[2])
        if index == nil then
            return { cmd = "error", message = "invalid turret index: " .. cleaned[2] }
        end
        return { cmd = "clear", index = index, all = false }
    elseif sub == "mode" then
        if count ~= 3 then
            return { cmd = "error", message = "usage: turretammo mode <index> <fill|one>" }
        end
        local index = parse_positive_int(cleaned[2])
        if index == nil then
            return { cmd = "error", message = "invalid turret index: " .. cleaned[2] }
        end
        local mode = M.normalize_load_mode(cleaned[3])
        if mode == nil then
            return { cmd = "error", message = "invalid load mode: " .. cleaned[3] .. " (use fill or one)" }
        end
        return { cmd = "mode", index = index, mode = mode }
    elseif sub == "send" then
        if count < 3 then
            return { cmd = "error", message = "usage: turretammo send <bot name> <turret index>" }
        end
        local index = parse_positive_int(cleaned[count])
        if index == nil then
            return { cmd = "error", message = "invalid turret index: " .. cleaned[count] }
        end
        local name_parts = {}
        local n_parts = 0
        for i = 2, count - 1 do
            n_parts = n_parts + 1
            name_parts[n_parts] = cleaned[i]
        end
        local bot_name = M.trim(table.concat(name_parts, " "))
        if bot_name == "" then
            return { cmd = "error", message = "usage: turretammo send <bot name> <turret index>" }
        end
        return { cmd = "send", bot_name = bot_name, index = index }
    end
    return { cmd = "error", message = "unknown subcommand: " .. cleaned[1] }
end

-- Resolves a bot name against living player-team bots (exact case-insensitive, else unique prefix).
function M.resolve_bot_name(query, bots)
    local q = M.normalize_identifier(query)
    if q == nil then
        return nil, "empty"
    end
    if type(bots) ~= "table" then
        return nil, "not_found"
    end
    local prefixes = {}
    local prefix_count = 0
    for _, bot in ipairs(bots) do
        local name = type(bot) == "string" and bot or (bot and bot.name)
        local norm = M.normalize_identifier(name)
        if norm ~= nil then
            if norm == q then
                return bot, "exact"
            elseif string.sub(norm, 1, #q) == q then
                prefix_count = prefix_count + 1
                prefixes[prefix_count] = bot
            end
        end
    end
    if prefix_count == 1 then
        return prefixes[1], "prefix"
    elseif prefix_count > 1 then
        return nil, "ambiguous", prefixes
    end
    return nil, "not_found"
end

-- Resolves a bot by exact character ID against living player-team bots (Q8: never falls back to name/prefix).
function M.resolve_bot_by_id(bot_id, bots)
    if type(bot_id) ~= "number" or type(bots) ~= "table" then
        return nil, "not_found"
    end
    for _, bot in ipairs(bots) do
        if type(bot) == "table" and bot.id == bot_id then
            return bot, "id"
        end
    end
    return nil, "not_found"
end

-- Aggregates usable ammo boxes aboard (outside turret loaders) as "identifier x count", sorted by identifier.
function M.count_ammo_aboard(boxes)
    local counts = {}
    if type(boxes) == "table" then
        for _, box in ipairs(boxes) do
            if box ~= nil and box.removed ~= true and box.in_turret_loader ~= true
                and type(box.condition) == "number" and box.condition > 0 then
                local id = M.normalize_identifier(box.identifier)
                if id ~= nil then
                    counts[id] = (counts[id] or 0) + 1
                end
            end
        end
    end
    local ids = {}
    local n = 0
    for id in pairs(counts) do
        n = n + 1
        ids[n] = id
    end
    table.sort(ids)
    local parts = {}
    for i = 1, n do
        local id = ids[i]
        parts[i] = id .. " x " .. tostring(counts[id])
    end
    return n > 0 and table.concat(parts, ", ") or "none"
end

function M.format_list_entry(entry)
    local is_refill = entry.loader_mode == M.LOADER_REFILL
    local loader_text
    if entry.loader_name == nil then
        loader_text = "none"
    elseif is_refill then
        local mode_label = entry.load_mode == M.LOAD_MODE_ONE and "Load one" or "Fill"
        loader_text = entry.loader_name .. " (cap " .. tostring(entry.capacity)
            .. ", mode: " .. mode_label .. ")"
    elseif type(entry.capacity) == "number" and entry.capacity > 1 then
        loader_text = entry.loader_name .. " (cap " .. tostring(entry.capacity) .. ", multi-slot: not yet)"
    else
        loader_text = entry.loader_name
    end
    local loaded_text
    if is_refill then
        -- A six-slot loader holds several shells: list every type with its count, first to fire first.
        local parts = {}
        for i, group in ipairs(M.group_loaded_items(entry.contained)) do
            parts[i] = group.identifier .. " x" .. tostring(group.count)
        end
        loaded_text = #parts > 0 and table.concat(parts, ", ") or "empty"
    elseif entry.loaded_id == nil then
        loaded_text = "empty"
    else
        local cond = type(entry.loaded_condition) == "number"
            and string.format("%.0f", entry.loaded_condition)
            or "?"
        loaded_text = entry.loaded_id .. " (" .. cond .. ")"
    end
    local wanted_text = entry.wanted or "none"
    local aboard_text = (entry.aboard_text ~= nil and entry.aboard_text ~= "") and entry.aboard_text or "none"
    return string.format(
        "[%d] %s | loader: %s | loaded: %s | wanted: %s | aboard: %s",
        entry.index,
        entry.turret_name or "turret",
        loader_text,
        loaded_text,
        wanted_text,
        aboard_text
    )
end

return M
