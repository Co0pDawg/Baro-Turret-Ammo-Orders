-- Pure row and footer model for the Turret Ammo Orders icon-menu picker panel (no game globals).
-- Target: Lua 5.2 semantics (MoonSharp and PUC-Rio Lua 5.4).

local logic = require("TurretAmmoOrders.logic")

local M = {}

M.MAX_FULL_TILES = 7
M.TILE_GAP = 0.012
M.FULL_TILE_HEIGHT = 0.88
M.MULTI_SLOT_TEXT = "Multi-slot loader: not supported yet"
M.NO_LOADERS_TEXT = "No turrets with an ammo loader on the main submarine."
M.NO_TURRETS_TEXT = "No turrets found on main submarine."
M.STATUS_NO_CHOICE = "No choice: bots reload as usual"
M.CHOSEN_TOOLTIP_SUFFIX = "Click again to clear"
M.IN_LOADER_TOOLTIP = " in the loader"
M.MODE_FILL_TEXT = "Mode: Fill"
M.MODE_ONE_TEXT = "Mode: Load one"
M.MODE_BUTTON_TOOLTIP = "Fill: load every slot with your chosen shell when there is no target, or with one Send.\n"
    .. "Load one: keep only one shell of your choice as the next shot."

local function non_empty(value)
    return type(value) == "string" and value ~= ""
end

local function clamp(value, lo, hi)
    if value < lo then
        return lo
    end
    if value > hi then
        return hi
    end
    return value
end

-- M1: the panel lists only turrets whose loader was found with an ItemContainer (loader_name and capacity >= 1).
function M.has_usable_loader(entry)
    return type(entry) == "table"
        and entry.loader_name ~= nil
        and type(entry.capacity) == "number"
        and entry.capacity >= 1
end

-- S1: how the entry's loader takes the chosen ammo ("single", "refill" or "multi"), nil without a usable loader. An
-- entry without loader_mode is read from its capacity: more than one slot counts as "multi".
function M.get_loader_mode(entry)
    if not M.has_usable_loader(entry) then
        return nil
    end
    local mode = entry.loader_mode
    if mode == logic.LOADER_SINGLE or mode == logic.LOADER_REFILL or mode == logic.LOADER_MULTI then
        return mode
    end
    return logic.loader_mode(entry.capacity, false)
end

-- M3: who mans the turret (bot name, "You / a player", or "Unmanned") and kind ("bot"|"player"|"unmanned").
function M.format_manned(manned_by)
    if type(manned_by) == "table" then
        if manned_by.kind == "bot" and non_empty(manned_by.name) then
            return manned_by.name, "bot"
        end
        if manned_by.kind == "player" then
            return "You / a player", "player"
        end
    end
    return "Unmanned", "unmanned"
end

-- U4 & Q8: living player-team bots ({name, id}), sorted deterministically by name then id,
-- with duplicate names labelled "Name", "Name (2)", ... in id order.
function M.sort_bots(bots)
    local out = {}
    local count = 0
    if type(bots) == "table" then
        for _, bot in ipairs(bots) do
            if type(bot) == "table" and type(bot.id) == "number" and non_empty(bot.name) then
                local trimmed = logic.trim(bot.name)
                if trimmed ~= "" then
                    count = count + 1
                    out[count] = {
                        id = bot.id,
                        name = trimmed,
                        label = trimmed,
                    }
                end
            end
        end
    end
    table.sort(out, function(a, b)
        local la = string.lower(a.name)
        local lb = string.lower(b.name)
        if la ~= lb then
            return la < lb
        end
        if a.name ~= b.name then
            return a.name < b.name
        end
        return a.id < b.id
    end)
    local seen_name = {}
    for i = 1, count do
        local b = out[i]
        local n = (seen_name[b.name] or 0) + 1
        seen_name[b.name] = n
        if n > 1 then
            b.label = b.name .. " (" .. tostring(n) .. ")"
        end
    end
    return out
end

-- M4: up to 7 square tiles at full size; more shrink proportionally to fit the tile area.
function M.compute_tile_layout(tile_count)
    local n = type(tile_count) == "number" and tile_count or 0
    local base_w = (1.0 - (M.MAX_FULL_TILES - 1) * M.TILE_GAP) / M.MAX_FULL_TILES
    if n <= M.MAX_FULL_TILES then
        return {
            width = base_w,
            height = M.FULL_TILE_HEIGHT,
            gap = M.TILE_GAP,
        }
    end
    local scale = M.MAX_FULL_TILES / n
    local gap = M.TILE_GAP * scale
    local width = (1.0 - (n - 1) * gap) / n
    local height = M.FULL_TILE_HEIGHT * scale
    return {
        width = width,
        height = height,
        gap = gap,
    }
end

-- Resolves an actively loaded (Condition > 0) ammo box for M4/M7.
local function resolve_active_loaded(entry)
    if type(entry) ~= "table" then
        return nil, nil, 0
    end
    local loaded_id = logic.normalize_identifier(entry.loaded_id)
    if loaded_id == nil then
        return nil, nil, 0
    end
    if type(entry.loaded_condition) == "number" and entry.loaded_condition <= 0 then
        return nil, nil, 0
    end
    if entry.loaded_condition == nil and type(entry.contained) == "table" and #entry.contained > 0 then
        if logic.first_usable_item(entry.contained) == nil then
            return nil, nil, 0
        end
    end
    local pct = type(entry.loaded_condition_pct) == "number" and entry.loaded_condition_pct
        or (type(entry.loaded_condition) == "number" and entry.loaded_condition or 100)
    pct = clamp(pct, 0, 100)
    local name = non_empty(entry.loaded_name) and entry.loaded_name or loaded_id
    return loaded_id, name, pct
end

local function spare_count_for(entry, target_id)
    if target_id == nil or type(entry) ~= "table" or type(entry.aboard) ~= "table" then
        return 0
    end
    for _, item in ipairs(entry.aboard) do
        if type(item) == "table" and logic.normalize_identifier(item.identifier) == target_id then
            return type(item.count) == "number" and item.count or 0
        end
    end
    return 0
end

local function resolve_ammo_name(entry, target_id)
    if target_id == nil then
        return ""
    end
    if type(entry) == "table" then
        if logic.normalize_identifier(entry.wanted) == target_id and non_empty(entry.wanted_name) then
            return entry.wanted_name
        end
        if type(entry.aboard) == "table" then
            for _, item in ipairs(entry.aboard) do
                if type(item) == "table" and logic.normalize_identifier(item.identifier) == target_id
                    and non_empty(item.name) then
                    return item.name
                end
            end
        end
        if logic.normalize_identifier(entry.loaded_id) == target_id and non_empty(entry.loaded_name) then
            return entry.loaded_name
        end
    end
    return target_id
end

-- M4, M6, M7: tiles for a loader = types aboard + chosen type + loaded type (even at x0 spare), ordered by display
-- name then identifier. S1: a refill loader has a loaded type for each type among its shells (the count on a tile
-- stays the spare boxes outside every loader; its tooltip says how many are in this one). Other multi-slot and
-- no-loader entries return {}.
function M.build_tiles(entry)
    local mode = M.get_loader_mode(entry)
    if not logic.is_loader_mode_acted_on(mode) then
        return {}
    end
    local is_refill = mode == logic.LOADER_REFILL
    local by_id = {}
    if type(entry.aboard) == "table" then
        for _, item in ipairs(entry.aboard) do
            if type(item) == "table" then
                local id = logic.normalize_identifier(item.identifier)
                local qty = type(item.count) == "number" and item.count or 0
                if id ~= nil and qty > 0 then
                    by_id[id] = {
                        identifier = id,
                        name = non_empty(item.name) and item.name or id,
                        count = qty,
                    }
                end
            end
        end
    end
    local wanted = logic.normalize_identifier(entry.wanted)
    if wanted ~= nil and by_id[wanted] == nil then
        by_id[wanted] = {
            identifier = wanted,
            name = non_empty(entry.wanted_name) and entry.wanted_name or wanted,
            count = 0,
        }
    end
    local loaded_id, loaded_pct = nil, 0
    local in_loader = {}
    if is_refill then
        for _, group in ipairs(logic.group_loaded_items(entry.contained)) do
            in_loader[group.identifier] = group
            if by_id[group.identifier] == nil then
                by_id[group.identifier] = {
                    identifier = group.identifier,
                    name = non_empty(group.name) and group.name or group.identifier,
                    count = 0,
                }
            end
        end
    else
        local loaded_name
        loaded_id, loaded_name, loaded_pct = resolve_active_loaded(entry)
        if loaded_id ~= nil and by_id[loaded_id] == nil then
            by_id[loaded_id] = {
                identifier = loaded_id,
                name = loaded_name,
                count = 0,
            }
        end
    end
    local list = {}
    local count = 0
    for _, item in pairs(by_id) do
        count = count + 1
        list[count] = item
    end
    table.sort(list, function(a, b)
        local la = string.lower(a.name)
        local lb = string.lower(b.name)
        if la ~= lb then
            return la < lb
        end
        return a.identifier < b.identifier
    end)
    local tiles = {}
    for i = 1, count do
        local item = list[i]
        local is_chosen = (wanted ~= nil and item.identifier == wanted)
        local held = in_loader[item.identifier]
        local is_loaded, tile_pct, held_count
        if is_refill then
            is_loaded = held ~= nil
            tile_pct = is_loaded and clamp(held.condition_pct, 0, 100) or 0
            held_count = is_loaded and held.count or 0
        else
            is_loaded = (loaded_id ~= nil and item.identifier == loaded_id)
            tile_pct = is_loaded and loaded_pct or 0
            held_count = is_loaded and 1 or 0
        end
        local is_dimmed = (item.count == 0 and not is_loaded)
        local tooltip = item.name
        if is_refill and held_count > 0 then
            tooltip = tooltip .. "\n" .. tostring(held_count) .. M.IN_LOADER_TOOLTIP
        end
        if is_chosen then
            tooltip = tooltip .. "\n" .. M.CHOSEN_TOOLTIP_SUFFIX
        end
        tiles[i] = {
            identifier = item.identifier,
            name = item.name,
            count = item.count,
            count_text = "x" .. tostring(item.count),
            is_chosen = is_chosen,
            is_loaded = is_loaded,
            loaded_pct = tile_pct,
            is_dimmed = is_dimmed,
            tooltip = tooltip,
        }
    end
    return tiles
end

-- Send is offered for a turret the mod acts on with no bot gunner and a chosen type:
--   Fill (default for refill): while a Send job is running (disabled) or fewer usable shells of the choice than
--                              Capacity are loaded and a spare is aboard;
--   Load one / single-slot:    while the loader holds no usable box/shell of the choice and a spare is aboard.
function M.is_send_offered(entry, manned_kind)
    local mode = M.get_loader_mode(entry)
    if not logic.is_loader_mode_acted_on(mode) then
        return false
    end
    if manned_kind == "bot" then
        return false
    end
    local wanted = logic.normalize_identifier(entry.wanted)
    if wanted == nil then
        return false
    end
    if mode == logic.LOADER_REFILL and entry.load_mode ~= logic.LOAD_MODE_ONE then
        if non_empty(entry.send_job_bot) then
            return true
        end
        local cap = type(entry.capacity) == "number" and entry.capacity or 0
        if logic.count_usable_wanted(wanted, entry.contained or {}) >= cap then
            return false
        end
        return spare_count_for(entry, wanted) > 0
    end
    if logic.has_wanted_loaded(wanted, entry.contained or {}) then
        return false
    end
    return spare_count_for(entry, wanted) > 0
end

-- Status text and colour ("grey" | "orange" | "green" | "red") in exact precedence order.
-- For a refill loader, Ready requires the next shell (lowest occupied slot) to be a usable shell of the pick.
function M.format_status(entry, manned_text, manned_kind)
    if not M.has_usable_loader(entry) then
        return "", "grey"
    end
    local mode = M.get_loader_mode(entry)
    if mode == logic.LOADER_MULTI then
        return M.MULTI_SLOT_TEXT, "grey"
    end
    local wanted = logic.normalize_identifier(entry.wanted)
    if wanted == nil then
        return M.STATUS_NO_CHOICE, "grey"
    end
    local ammo_name = resolve_ammo_name(entry, wanted)
    local is_fill = mode == logic.LOADER_REFILL and entry.load_mode ~= logic.LOAD_MODE_ONE
    local cap = type(entry.capacity) == "number" and entry.capacity or 0
    local wanted_count = is_fill and logic.count_usable_wanted(wanted, entry.contained or {}) or 0
    if is_fill and non_empty(entry.send_job_bot) then
        return string.format("%s is filling %s (%d/%d)", entry.send_job_bot, ammo_name, wanted_count, cap), "orange"
    end
    if non_empty(entry.pending_bot) then
        if is_fill and entry.pending_is_top_up == true then
            return string.format("%s is filling %s (%d/%d)", entry.pending_bot, ammo_name, wanted_count, cap), "orange"
        end
        return entry.pending_bot .. " is swapping to " .. ammo_name, "orange"
    end
    if type(entry.backoff_seconds) == "number" and entry.backoff_seconds > 0 then
        local secs = math.max(1, math.ceil(entry.backoff_seconds))
        if entry.has_nuclear_failure == true then
            return string.format("Nuclear ammo not loaded, retrying in %d s", secs), "orange"
        end
        return string.format("Retrying in %d s", secs), "orange"
    end
    local is_ready
    if mode == logic.LOADER_REFILL then
        is_ready = logic.is_next_shell_wanted(wanted, entry.contained)
    else
        is_ready = logic.has_wanted_loaded(wanted, entry.contained or {})
    end
    if is_ready then
        if is_fill and cap > 0 and wanted_count < cap then
            return string.format("Ready: %s (%d/%d)", ammo_name, wanted_count, cap), "green"
        end
        return "Ready: " .. ammo_name, "green"
    end
    if logic.has_wanted_loaded(wanted, entry.contained or {}) then
        -- A refill loader holds the pick behind another shell: the reorder puts it first within about a second.
        return "Moving to the front: " .. ammo_name, "orange"
    end
    if spare_count_for(entry, wanted) <= 0 then
        return "None left: " .. ammo_name, "red"
    end
    if manned_kind == "bot" then
        return "Waiting for " .. tostring(manned_text or "bot"), "orange"
    end
    return "Send a bot: " .. ammo_name, "orange"
end

-- Builds one UI row model from a turret entry, sorted {id, name, label} bots, and optional display name.
function M.build_row(entry, sorted_bots, display_name)
    local bots = type(sorted_bots) == "table" and sorted_bots or {}
    local index = entry.index
    local raw_name = non_empty(entry.turret_name) and entry.turret_name or "turret"
    local shown_name = non_empty(display_name) and display_name or raw_name
    local name_tooltip = "console index " .. tostring(index or 0)
    local crew_text, manned_kind = M.format_manned(entry.manned_by)
    local wanted = logic.normalize_identifier(entry.wanted)
    local loader_mode = M.get_loader_mode(entry)
    local is_refill = loader_mode == logic.LOADER_REFILL
    local load_mode = is_refill
        and (entry.load_mode == logic.LOAD_MODE_ONE and logic.LOAD_MODE_ONE or logic.LOAD_MODE_FILL)
        or nil
    local show_mode_btn = is_refill
    local mode_btn_text = show_mode_btn
        and (load_mode == logic.LOAD_MODE_ONE and M.MODE_ONE_TEXT or M.MODE_FILL_TEXT)
        or nil
    local mode_btn_tooltip = show_mode_btn and M.MODE_BUTTON_TOOLTIP or nil
    local is_multi_slot = loader_mode == logic.LOADER_MULTI
    local show_tiles = logic.is_loader_mode_acted_on(loader_mode)
    local tiles = M.build_tiles(entry)
    local tile_layout = M.compute_tile_layout(#tiles)
    local status_text, status_color = M.format_status(entry, crew_text, manned_kind)
    local is_swapping = non_empty(entry.pending_bot)
        or (is_refill and load_mode == logic.LOAD_MODE_FILL and non_empty(entry.send_job_bot))
    local is_backed_off = type(entry.backoff_seconds) == "number" and entry.backoff_seconds > 0
    local show_send = M.is_send_offered(entry, manned_kind)
    local send_bots = {}
    if show_send then
        for i = 1, #bots do
            send_bots[i] = bots[i]
        end
    end
    return {
        index = index,
        turret_id = entry.turret_id,
        turret_name = raw_name,
        display_name = shown_name,
        name_tooltip = name_tooltip,
        crew_text = crew_text,
        manned_kind = manned_kind,
        wanted = wanted,
        loader_mode = loader_mode,
        load_mode = load_mode,
        show_mode_btn = show_mode_btn,
        mode_btn_text = mode_btn_text,
        mode_btn_tooltip = mode_btn_tooltip,
        is_multi_slot = is_multi_slot,
        show_tiles = show_tiles,
        tiles = tiles,
        tile_layout = tile_layout,
        status_text = status_text,
        status_color = status_color,
        show_send = show_send,
        send_bots = send_bots,
        send_enabled = show_send and #send_bots > 0 and not is_swapping and not is_backed_off,
    }
end

-- M1 & M2: filters to turrets with a usable loader (loader_name and capacity >= 1), preserves original console
-- indexes without renumbering, and numbers duplicate display names " 1", " 2" ... over the shown rows.
function M.build_rows(list_data)
    if type(list_data) ~= "table" or type(list_data.turrets) ~= "table" then
        return {}
    end
    local sorted_bots = M.sort_bots(list_data.bots)
    local kept = {}
    local kept_count = 0
    local name_totals = {}
    for _, entry in ipairs(list_data.turrets) do
        if M.has_usable_loader(entry) then
            kept_count = kept_count + 1
            kept[kept_count] = entry
            local raw_name = non_empty(entry.turret_name) and entry.turret_name or "turret"
            name_totals[raw_name] = (name_totals[raw_name] or 0) + 1
        end
    end
    local seen_names = {}
    local rows = {}
    for i = 1, kept_count do
        local entry = kept[i]
        local raw_name = non_empty(entry.turret_name) and entry.turret_name or "turret"
        local shown_name = raw_name
        if (name_totals[raw_name] or 0) > 1 then
            local n = (seen_names[raw_name] or 0) + 1
            seen_names[raw_name] = n
            shown_name = raw_name .. " " .. tostring(n)
        end
        rows[i] = M.build_row(entry, sorted_bots, shown_name)
    end
    return rows
end

-- Q8: keeps a row's selected bot stable across refreshes by exact character ID.
-- Falls back to the first bot when gone (never prefix-matches). Returns (1-based index, bot) or (nil, nil).
function M.pick_selected_bot(send_bots, preferred_id)
    if type(send_bots) ~= "table" or #send_bots == 0 then
        return nil, nil
    end
    if type(preferred_id) == "number" then
        for i, bot in ipairs(send_bots) do
            if type(bot) == "table" and bot.id == preferred_id then
                return i, bot
            end
        end
    end
    return 1, send_bots[1]
end

-- M9 & Q6: one-line footer showing the last result, or the newest event when it is strictly newer,
-- plus "swap logic disabled this round" when swap_disabled is true.
function M.build_footer(last_result, events, swap_disabled, result_seq, event_seq)
    local newest_ev = nil
    if type(events) == "table" then
        for i = #events, 1, -1 do
            local ev = events[i]
            if type(ev) == "table" and non_empty(ev.message) then
                newest_ev = ev
                break
            end
        end
    end
    local has_result = non_empty(last_result)
    local has_event = newest_ev ~= nil
    local text = ""
    local source = "none"
    if has_event and not has_result then
        text = newest_ev.message
        source = "event"
    elseif has_result and not has_event then
        text = last_result
        source = "result"
    elseif has_result and has_event then
        local ev_ord = type(event_seq) == "number" and event_seq or 0
        local res_ord = type(result_seq) == "number" and result_seq or -1
        if ev_ord > res_ord then
            text = newest_ev.message
            source = "event"
        else
            text = last_result
            source = "result"
        end
    end
    if swap_disabled == true then
        if text ~= "" then
            text = text .. " | swap logic disabled this round"
        else
            text = "swap logic disabled this round"
        end
    end
    return {
        text = text,
        source = source,
    }
end

-- F1 & M10: two row models share one widget structure when turret id, index, show_tiles, is_multi_slot,
-- show_send, ordered tile identifiers, and ordered send-bot ids and labels all match.
function M.is_same_row_structure(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then
        return false
    end
    if a.turret_id ~= b.turret_id or a.index ~= b.index then
        return false
    end
    if (a.show_tiles == true) ~= (b.show_tiles == true) then
        return false
    end
    if (a.is_multi_slot == true) ~= (b.is_multi_slot == true) then
        return false
    end
    if (a.show_send == true) ~= (b.show_send == true) then
        return false
    end
    if (a.show_mode_btn == true) ~= (b.show_mode_btn == true) then
        return false
    end
    local t_a = a.tiles or {}
    local t_b = b.tiles or {}
    local t_len = #t_a
    if t_len ~= #t_b then
        return false
    end
    for i = 1, t_len do
        if t_a[i].identifier ~= t_b[i].identifier then
            return false
        end
    end
    local sb_a = a.send_bots or {}
    local sb_b = b.send_bots or {}
    local sb_len = #sb_a
    if sb_len ~= #sb_b then
        return false
    end
    for i = 1, sb_len do
        if sb_a[i].id ~= sb_b[i].id or sb_a[i].label ~= sb_b[i].label then
            return false
        end
    end
    return true
end

-- N2: two ordered row lists represent the same turret list when count, turret IDs, and order match.
function M.is_same_turret_list(a_rows, b_rows)
    if type(a_rows) ~= "table" or type(b_rows) ~= "table" then
        return false
    end
    local n = #a_rows
    if n ~= #b_rows then
        return false
    end
    for i = 1, n do
        local a = a_rows[i]
        local b = b_rows[i]
        if type(a) ~= "table" or type(b) ~= "table" then
            return false
        end
        if a.turret_id ~= b.turret_id then
            return false
        end
        if a.turret_id == nil and a.index ~= b.index then
            return false
        end
    end
    return true
end

return M
