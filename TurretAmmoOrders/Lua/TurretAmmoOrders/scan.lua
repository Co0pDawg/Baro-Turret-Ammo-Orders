-- Resumable, budgeted submarine scan shared by the picker panel and main-sub gunners (rules F3, F4, F6, H7).
-- Pure Lua logic with all game reads and clocks injected; no game globals.
-- Target: Lua 5.2 semantics (MoonSharp and PUC-Rio Lua 5.4).

local M = {}

-- Per-think Lua budgets in seconds of real clock (F3).
M.STEADY_BUDGET = 0.002
M.FIRST_SCAN_BUDGET = 0.006
-- Per-think item and turret backstop caps (F3).
M.STEADY_ITEM_CAP = 120
M.FIRST_SCAN_ITEM_CAP = 300
M.STEADY_TURRET_CAP = 4
M.FIRST_SCAN_TURRET_CAP = 8
-- How many items are processed between real-clock checks (F3).
M.CLOCK_CHECK_STRIDE = 4
-- Delay after a completed pass before starting the next pass (F4).
M.PASS_INTERVAL = 1.0
-- Maximum age of cached turrets/loaders before re-finding them (F4).
M.TURRET_REFRESH_INTERVAL = 30.0

-- Wraps a C# List<Item> (0-based, .Count) or a 1-based Lua table without copying it (F3).
function M.wrap_snapshot(raw)
    if raw == nil then
        return { raw = nil, count = 0, zero_based = false }
    end
    if type(raw) == "table" and raw.Count == nil then
        return { raw = raw, count = #raw, zero_based = false }
    end
    local ok_c, cnt = pcall(function() return raw.Count end)
    if ok_c and type(cnt) == "number" then
        return { raw = raw, count = cnt, zero_based = true }
    end
    local ok_l, len = pcall(function() return raw.Length end)
    if ok_l and type(len) == "number" then
        return { raw = raw, count = len, zero_based = true }
    end
    local ok_n, n = pcall(function() return #raw end)
    if ok_n and type(n) == "number" then
        return { raw = raw, count = n, zero_based = false }
    end
    return { raw = raw, count = 0, zero_based = false }
end

function M.snapshot_get(snap, one_based_index)
    if snap.zero_based then
        return snap.raw[one_based_index - 1]
    end
    return snap.raw[one_based_index]
end

local function make_config(opts)
    opts = type(opts) == "table" and opts or {}
    return {
        steady_budget = opts.steady_budget or M.STEADY_BUDGET,
        first_scan_budget = opts.first_scan_budget or M.FIRST_SCAN_BUDGET,
        steady_item_cap = opts.steady_item_cap or M.STEADY_ITEM_CAP,
        first_scan_item_cap = opts.first_scan_item_cap or M.FIRST_SCAN_ITEM_CAP,
        steady_turret_cap = opts.steady_turret_cap or M.STEADY_TURRET_CAP,
        first_scan_turret_cap = opts.first_scan_turret_cap or M.FIRST_SCAN_TURRET_CAP,
        clock_stride = opts.clock_stride or M.CLOCK_CHECK_STRIDE,
        pass_interval = opts.pass_interval or M.PASS_INTERVAL,
        turret_refresh_interval = opts.turret_refresh_interval or M.TURRET_REFRESH_INTERVAL,
    }
end

function M.new_state(opts)
    return {
        sub_id = nil,
        turret_cache = nil,
        accept_cache = {},
        any_loader_accepts = {},
        pass = nil,
        pass_requested = false,
        published = nil,
        last_pass_end = nil,
        last_pass_items = 0,
        config = make_config(opts),
    }
end

-- F6: clear all cached state on round end and stop.
function M.reset(state)
    state.sub_id = nil
    state.turret_cache = nil
    state.accept_cache = {}
    state.any_loader_accepts = {}
    state.pass = nil
    state.pass_requested = false
    state.published = nil
    state.last_pass_end = nil
    state.last_pass_items = 0
end

-- F6: stop any unfinished pass when the panel closes; keep caches, last published rows, and any request.
function M.pause(state)
    state.pass = nil
end

function M.invalidate_turrets(state)
    state.turret_cache = nil
    state.any_loader_accepts = {}
    state.pass = nil
    state.pass_requested = true
end

-- H2: start a pass on the next step without waiting for PASS_INTERVAL, or right after a running pass finishes.
function M.request_pass(state)
    state.pass_requested = true
end

function M.get_turret_cache(state, current_sub_id)
    if current_sub_id == nil then
        return nil
    end
    local tc = state.turret_cache
    if tc ~= nil and tc.sub_id == current_sub_id then
        return tc
    end
    return nil
end

function M.get_published(state, current_sub_id)
    if current_sub_id == nil then
        return nil
    end
    if state.published ~= nil and state.published.sub_id == current_sub_id then
        return state.published
    end
    return nil
end

function M.get_cached_turret(state, turret_id, current_sub_id)
    local tc = M.get_turret_cache(state, current_sub_id)
    if tc == nil then
        return nil, nil, nil
    end
    if turret_id == nil then
        return nil, nil, tc
    end
    local hit = tc.turrets_by_id[turret_id]
    if hit == nil then
        return nil, nil, tc
    end
    return hit.record, hit.index, tc
end

-- H1: patch the published row (by turret id) and bots, and mark turret_id dirty on any running pass
-- without dropping the pass so fast clicking never undoes a click or stops counts from finishing.
function M.replace_row(state, turret_id, entry, bots)
    local pub = state.published
    if pub ~= nil then
        if bots ~= nil then
            pub.bots = bots
        end
        if turret_id ~= nil and entry ~= nil and type(pub.turrets) == "table" then
            for i, row in ipairs(pub.turrets) do
                if row.turret_id == turret_id then
                    pub.turrets[i] = entry
                    break
                end
            end
        end
    end
    if state.pass ~= nil and turret_id ~= nil then
        state.pass.dirty_turrets[turret_id] = true
    end
    return pub
end

local function is_turret_record_stale(ops, rec, sub)
    if ops.is_removed(rec.item) or not ops.is_same_sub(rec.item, sub) then
        return true
    end
    return rec.loader_item ~= nil and ops.is_removed(rec.loader_item)
end

local function is_turret_cache_stale(state, ops, sub, sub_id, wall_now)
    local tc = state.turret_cache
    if tc == nil or tc.sub_id ~= sub_id then
        return true
    end
    if tc.found_at == nil or (wall_now - tc.found_at) >= state.config.turret_refresh_interval then
        return true
    end
    for i = 1, tc.count do
        if is_turret_record_stale(ops, tc.turrets[i], sub) then
            return true
        end
    end
    return false
end

local function build_entry_for_record(state, ops, pass, sub, idx, rec)
    if is_turret_record_stale(ops, rec, sub) then
        -- A cached turret or loader was removed mid-pass: drop this pass and rediscover on next step.
        M.invalidate_turrets(state)
        return nil
    end
    local aboard_info = rec.loader_id ~= nil and pass.aboard_by_loader_id[rec.loader_id] or nil
    return ops.build_turret_entry(idx, rec, aboard_info, pass.bots_raw)
end

local function check_any_loader_accepts(state, ops, tc, identifier, prefab)
    local cached = state.any_loader_accepts[identifier]
    if cached ~= nil then
        return cached
    end
    local any_yes = false
    for i = 1, tc.unique_loader_count do
        local ul = tc.unique_loaders[i]
        local lid = ul.loader_id
        local accepted
        if lid ~= nil then
            local per_loader = state.accept_cache[lid]
            if per_loader == nil then
                per_loader = {}
                state.accept_cache[lid] = per_loader
            end
            accepted = per_loader[identifier]
            if accepted == nil then
                accepted = ops.can_loader_contain_prefab(ul.loader_container, prefab, identifier) == true
                per_loader[identifier] = accepted
            end
        else
            accepted = ops.can_loader_contain_prefab(ul.loader_container, prefab, identifier) == true
        end
        if accepted then
            any_yes = true
        end
    end
    state.any_loader_accepts[identifier] = any_yes
    return any_yes
end

local function build_aboard_by_loader_id(state, ops, tc, pass)
    local aboard_by_loader = {}
    for i = 1, tc.unique_loader_count do
        local ul = tc.unique_loaders[i]
        local lid = ul.loader_id
        if lid ~= nil then
            local per_loader = state.accept_cache[lid]
            local list = {}
            local parts = {}
            local a_count = 0
            for j = 1, pass.bucket_count do
                local bid = pass.bucket_ids[j]
                local bucket = pass.buckets[bid]
                local ok = per_loader ~= nil and per_loader[bid]
                if ok == nil then
                    ok = ops.can_loader_contain_prefab(ul.loader_container, bucket.prefab, bid) == true
                    if per_loader ~= nil then
                        per_loader[bid] = ok
                    end
                end
                if ok then
                    a_count = a_count + 1
                    list[a_count] = {
                        identifier = bucket.identifier,
                        name = bucket.name,
                        count = bucket.count,
                        boxes = bucket.boxes,
                    }
                    parts[a_count] = bucket.identifier .. " x " .. tostring(bucket.count)
                end
            end
            aboard_by_loader[lid] = {
                aboard = list,
                aboard_count = a_count,
                aboard_text = a_count > 0 and table.concat(parts, ", ") or "none",
            }
        end
    end
    return aboard_by_loader
end

local function start_new_pass(state, ops, sub, sub_id, wall_now)
    local snap = M.wrap_snapshot(ops.get_sub_items_snapshot(sub))
    local stale = is_turret_cache_stale(state, ops, sub, sub_id, wall_now)
    if not stale and state.turret_cache ~= nil and snap.count < state.turret_cache.count then
        stale = true
    end
    local first_scan = (state.published == nil)
    local cfg = state.config
    local stage = stale and "find_turrets" or "count_boxes"
    local pass = {
        sub = sub,
        sub_id = sub_id,
        snap = snap,
        items_total = snap.count,
        first_scan = first_scan,
        started_at = wall_now,
        budget = first_scan and cfg.first_scan_budget or cfg.steady_budget,
        item_cap = first_scan and cfg.first_scan_item_cap or cfg.steady_item_cap,
        turret_cap = first_scan and cfg.first_scan_turret_cap or cfg.steady_turret_cap,
        stage = stage,
        idx = 1,
        found_turrets = {},
        found_count = 0,
        found_racks = {},
        found_rack_count = 0,
        resolve_idx = 1,
        resolved_turrets = {},
        resolved_by_id = {},
        resolved_loader_ids = {},
        resolved_unique_loaders = {},
        resolved_unique_seen = {},
        resolved_unique_count = 0,
        buckets = {},
        bucket_ids = {},
        bucket_count = 0,
        aboard_by_loader_id = nil,
        entry_idx = 1,
        entries = {},
        entry_count = 0,
        dirty_turrets = {},
        bots_raw = nil,
        status_ok = nil,
        status_data = nil,
    }
    state.pass = pass
    state.pass_requested = false
    return pass
end

-- Advances the scan by at most one budgeted think step (F3, F4, F6).
-- Returns { state = "idle"|"working"|"ready"|"error", did_work = bool, completed = bool,
--           data = published_or_nil, items_in_pass = int_or_nil, error = msg_or_nil }.
function M.step(state, ops)
    local real_clock = ops.real_clock or os.clock
    local wall_clock = ops.wall_clock or real_clock
    local start_real = real_clock()

    if ops.is_round_started ~= nil and not ops.is_round_started() then
        M.reset(state)
        return { state = "idle", did_work = false, completed = false }
    end

    local sub, sub_id = ops.get_main_sub()
    if sub == nil or sub_id == nil then
        M.reset(state)
        return { state = "error", did_work = false, completed = false, error = "no main submarine loaded" }
    end

    if state.sub_id ~= nil and state.sub_id ~= sub_id then
        M.reset(state)
    end
    state.sub_id = sub_id

    -- Guard a pass against the sub changing midway.
    if state.pass ~= nil and state.pass.sub_id ~= sub_id then
        state.pass = nil
    end

    local wall_now = wall_clock()
    local pass = state.pass
    if pass == nil then
        if not state.pass_requested
            and state.published ~= nil and state.last_pass_end ~= nil
            and (wall_now - state.last_pass_end) < state.config.pass_interval then
            return {
                state = "idle",
                did_work = false,
                completed = false,
                data = state.published,
                items_in_pass = state.last_pass_items,
            }
        end
        pass = start_new_pass(state, ops, sub, sub_id, wall_now)
    end

    local deadline = start_real + pass.budget
    local stride = state.config.clock_stride
    local items_done = 0
    local last_sample = real_clock()
    local did_any = false

    local function budget_exceeded()
        local now_r = real_clock()
        local batch_cost = now_r - last_sample
        last_sample = now_r
        if batch_cost < 0 then
            batch_cost = 0
        end
        return now_r >= deadline or (now_r + batch_cost) > deadline
    end

    -- Stage 1: find turrets in the snapshot (resumable across thinks).
    if pass.stage == "find_turrets" then
        local snap = pass.snap
        local total = snap.count
        while pass.idx <= total do
            if items_done > 0 and items_done >= pass.item_cap then
                return { state = "working", did_work = true, completed = false, items_in_pass = pass.items_total }
            end
            if items_done > 0 and (items_done % stride == 0) and budget_exceeded() then
                return { state = "working", did_work = true, completed = false, items_in_pass = pass.items_total }
            end
            local item = M.snapshot_get(snap, pass.idx)
            pass.idx = pass.idx + 1
            items_done = items_done + 1
            did_any = true
            if item ~= nil and not ops.is_removed(item) then
                if ops.get_turret_component(item) ~= nil then
                    pass.found_count = pass.found_count + 1
                    pass.found_turrets[pass.found_count] = item
                elseif ops.is_railgun_rack ~= nil and ops.is_railgun_rack(item) and ops.is_same_sub(item, sub) then
                    pass.found_rack_count = pass.found_rack_count + 1
                    pass.found_racks[pass.found_rack_count] = item
                end
            end
        end
        table.sort(pass.found_turrets, function(a, b)
            return (tonumber(ops.entity_id(a)) or 0) < (tonumber(ops.entity_id(b)) or 0)
        end)
        pass.stage = "resolve_loaders"
        pass.resolve_idx = 1
        if did_any and (real_clock() - start_real) >= (pass.budget * 0.5) then
            return { state = "working", did_work = true, completed = false, items_in_pass = pass.items_total }
        end
    end

    -- Stage 1b: resolve loaders for each found turret (resumable across thinks).
    if pass.stage == "resolve_loaders" then
        local resolved_this_step = 0
        last_sample = real_clock()
        while pass.resolve_idx <= pass.found_count do
            if (did_any or resolved_this_step > 0)
                and (resolved_this_step >= pass.turret_cap or budget_exceeded()) then
                return { state = "working", did_work = true, completed = false, items_in_pass = pass.items_total }
            end
            local idx = pass.resolve_idx
            local turret_item = pass.found_turrets[idx]
            pass.resolve_idx = idx + 1
            resolved_this_step = resolved_this_step + 1
            did_any = true
            local tid = ops.entity_id(turret_item)
            local tcomp = ops.get_turret_component(turret_item)
            local loader_item, loader_container, loader_id, loader_name, capacity = ops.find_loader(turret_item)
            ops.collect_turret_loader_ids(turret_item, pass.resolved_loader_ids)
            local rec = {
                id = tid,
                item = turret_item,
                turret_comp = tcomp,
                loader_item = loader_item,
                loader_container = loader_container,
                loader_id = loader_id,
                loader_name = loader_name,
                capacity = capacity,
            }
            pass.resolved_turrets[idx] = rec
            if tid ~= nil then
                pass.resolved_by_id[tid] = { index = idx, record = rec }
            end
            if loader_container ~= nil then
                if loader_id ~= nil then
                    if not pass.resolved_unique_seen[loader_id] then
                        pass.resolved_unique_seen[loader_id] = true
                        pass.resolved_unique_count = pass.resolved_unique_count + 1
                        pass.resolved_unique_loaders[pass.resolved_unique_count] = {
                            loader_id = loader_id,
                            loader_container = loader_container,
                        }
                    end
                else
                    pass.resolved_unique_count = pass.resolved_unique_count + 1
                    pass.resolved_unique_loaders[pass.resolved_unique_count] = {
                        loader_id = nil,
                        loader_container = loader_container,
                    }
                end
            end
        end
        state.turret_cache = {
            sub_id = sub_id,
            found_at = wall_now,
            turrets = pass.resolved_turrets,
            turrets_by_id = pass.resolved_by_id,
            loader_ids = pass.resolved_loader_ids,
            railgun_racks = pass.found_racks,
            unique_loaders = pass.resolved_unique_loaders,
            unique_loader_count = pass.resolved_unique_count,
            count = pass.found_count,
        }
        state.any_loader_accepts = {}
        pass.stage = "count_boxes"
        pass.idx = 1
        if did_any and (real_clock() - start_real) >= (pass.budget * 0.5) then
            return { state = "working", did_work = true, completed = false, items_in_pass = pass.items_total }
        end
    end

    -- Stage 2: count free boxes in the snapshot (F4: read identifier first, drop unaccepted items immediately).
    if pass.stage == "count_boxes" then
        local tc = state.turret_cache
        if tc == nil or tc.sub_id ~= sub_id then
            state.pass = nil
            return { state = "working", did_work = true, completed = false }
        end
        if tc.unique_loader_count > 0 then
            local snap = pass.snap
            local total = snap.count
            last_sample = real_clock()
            while pass.idx <= total do
                if items_done > 0 and items_done >= pass.item_cap then
                    return { state = "working", did_work = true, completed = false, items_in_pass = pass.items_total }
                end
                if items_done > 0 and (items_done % stride == 0) and budget_exceeded() then
                    return { state = "working", did_work = true, completed = false, items_in_pass = pass.items_total }
                end
                local item = M.snapshot_get(snap, pass.idx)
                pass.idx = pass.idx + 1
                items_done = items_done + 1
                did_any = true
                if item ~= nil then
                    -- F4: read identifier first; drop items no loader accepts before any other read.
                    local box_id, prefab = ops.item_identifier_and_prefab(item)
                    if box_id ~= nil and check_any_loader_accepts(state, ops, tc, box_id, prefab) then
                        if not ops.is_removed(item) and ops.is_same_sub(item, sub) then
                            local cond = ops.item_condition(item)
                            if type(cond) == "number" and cond > 0
                                and not ops.is_in_turret_loader(item, tc.loader_ids) then
                                local bucket = pass.buckets[box_id]
                                if bucket == nil then
                                    pass.bucket_count = pass.bucket_count + 1
                                    pass.bucket_ids[pass.bucket_count] = box_id
                                    pass.buckets[box_id] = {
                                        identifier = box_id,
                                        prefab = prefab,
                                        name = ops.prefab_display_name(item, prefab, box_id),
                                        count = 1,
                                        boxes = { item },
                                        box_count = 1,
                                    }
                                else
                                    bucket.count = bucket.count + 1
                                    bucket.box_count = bucket.box_count + 1
                                    bucket.boxes[bucket.box_count] = item
                                end
                            end
                        end
                    end
                end
            end
            table.sort(pass.bucket_ids)
            pass.aboard_by_loader_id = build_aboard_by_loader_id(state, ops, tc, pass)
        else
            pass.aboard_by_loader_id = {}
        end
        pass.stage = "build_entries"
        pass.entry_idx = 1
        if did_any and (real_clock() - start_real) >= (pass.budget * 0.5) then
            return { state = "working", did_work = true, completed = false, items_in_pass = pass.items_total }
        end
    end

    -- Stage 3: settle status (Q6), read bots, and build turret entries (resumable across thinks).
    if pass.stage == "build_entries" then
        local tc = state.turret_cache
        if tc == nil or tc.sub_id ~= sub_id then
            state.pass = nil
            return { state = "working", did_work = true, completed = false }
        end
        if pass.bots_raw == nil then
            if ops.on_before_build_entries ~= nil then
                pass.status_ok, pass.status_data = ops.on_before_build_entries()
            end
            pass.bots_raw = ops.collect_player_bots()
            did_any = true
        end
        local built_this_step = 0
        last_sample = real_clock()
        while pass.entry_idx <= tc.count do
            if (built_this_step > 0 or (did_any and items_done > 0))
                and (built_this_step >= pass.turret_cap or budget_exceeded()) then
                return { state = "working", did_work = true, completed = false, items_in_pass = pass.items_total }
            end
            local idx = pass.entry_idx
            local entry = build_entry_for_record(state, ops, pass, sub, idx, tc.turrets[idx])
            if entry == nil then
                return { state = "working", did_work = true, completed = false, items_in_pass = pass.items_total }
            end
            pass.entry_count = pass.entry_count + 1
            pass.entries[pass.entry_count] = entry
            pass.entry_idx = idx + 1
            built_this_step = built_this_step + 1
            did_any = true
        end

        -- H1: rebuild each turret clicked during this pass from live state before publishing.
        if next(pass.dirty_turrets) ~= nil then
            for i = 1, pass.entry_count do
                local rec = tc.turrets[i]
                if rec ~= nil and rec.id ~= nil and pass.dirty_turrets[rec.id] then
                    if (built_this_step > 0 or (did_any and items_done > 0))
                        and (built_this_step >= pass.turret_cap or budget_exceeded()) then
                        return {
                            state = "working",
                            did_work = true,
                            completed = false,
                            items_in_pass = pass.items_total,
                        }
                    end
                    local entry = build_entry_for_record(state, ops, pass, sub, i, rec)
                    if entry == nil then
                        return {
                            state = "working",
                            did_work = true,
                            completed = false,
                            items_in_pass = pass.items_total,
                        }
                    end
                    pass.entries[i] = entry
                    pass.dirty_turrets[rec.id] = nil
                    built_this_step = built_this_step + 1
                    did_any = true
                end
            end
        end

        local bot_list = {}
        local b_count = 0
        for _, bot_entry in ipairs(pass.bots_raw) do
            b_count = b_count + 1
            bot_list[b_count] = { id = bot_entry.id, name = bot_entry.name }
        end
        local boxes_by_id = {}
        for i = 1, pass.bucket_count do
            local bid = pass.bucket_ids[i]
            boxes_by_id[bid] = pass.buckets[bid].boxes
        end

        local completed_at = wall_clock()
        local published = {
            sub_id = sub_id,
            started_at = pass.started_at,
            completed_at = completed_at,
            turrets = pass.entries,
            bots = bot_list,
            aboard_by_loader_id = pass.aboard_by_loader_id,
            boxes_by_id = boxes_by_id,
            loader_ids = tc.loader_ids,
            railgun_racks = tc.railgun_racks or {},
            status_ok = pass.status_ok,
            status_data = pass.status_data,
            items_in_pass = pass.items_total,
        }
        state.published = published
        state.last_pass_end = completed_at
        state.last_pass_items = pass.items_total
        state.pass = nil

        return {
            state = "ready",
            did_work = true,
            completed = true,
            data = published,
            items_in_pass = pass.items_total,
        }
    end

    return { state = "idle", did_work = false, completed = false }
end

return M
