-- Pure row and footer model for the Turret Ammo Orders picker panel (no game globals).
-- Target: Lua 5.2 semantics (MoonSharp and PUC-Rio Lua 5.4).

local logic = require("TurretAmmoOrders.logic")

local M = {}

M.MAX_FOOTER_EVENTS = 5
M.CHOSEN_PREFIX = "* "

local function non_empty(value)
    return type(value) == "string" and value ~= ""
end

-- U2: loader state string ("loaded: <display name> <pct>%", "empty", "no loader", or "multi-slot: not yet").
function M.format_loader_state(entry)
    if type(entry) ~= "table" or entry.loader_name == nil
        or type(entry.capacity) ~= "number" or entry.capacity < 1 then
        return "no loader"
    end
    if entry.capacity > 1 then
        return "multi-slot: not yet"
    end
    if entry.loaded_id == nil then
        return "empty"
    end
    local display = non_empty(entry.loaded_name) and entry.loaded_name or tostring(entry.loaded_id)
    local pct = entry.loaded_condition_pct
    if type(pct) == "number" then
        return string.format("loaded: %s %.0f%%", display, pct)
    end
    return "loaded: " .. display
end

-- U2: who mans the turret (bot name, "player", or "unmanned") and kind ("bot"|"player"|"unmanned").
function M.format_manned(manned_by)
    if type(manned_by) == "table" then
        if manned_by.kind == "bot" and non_empty(manned_by.name) then
            return manned_by.name, "bot"
        end
        if manned_by.kind == "player" then
            return "player", "player"
        end
    end
    return "unmanned", "unmanned"
end

-- U2: swap state ("swapping: <bot>", "paused <n> s", or blank "").
function M.format_swap_state(entry)
    if type(entry) ~= "table" then
        return ""
    end
    if non_empty(entry.pending_bot) then
        return "swapping: " .. entry.pending_bot
    end
    if type(entry.backoff_seconds) == "number" and entry.backoff_seconds > 0 then
        local secs = math.max(1, math.ceil(entry.backoff_seconds))
        return string.format("paused %d s", secs)
    end
    return ""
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

-- U3: ammo buttons for a single-slot loader (types aboard + chosen type at x0 if none aboard).
-- Multi-slot and no-loader rows return an empty list.
function M.build_ammo_buttons(entry)
    if type(entry) ~= "table" or entry.loader_name == nil or entry.capacity ~= 1 then
        return {}
    end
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
    local buttons = {}
    for i = 1, count do
        local item = list[i]
        local is_chosen = (wanted ~= nil and item.identifier == wanted)
        local base_label = item.name .. " x" .. tostring(item.count)
        buttons[i] = {
            identifier = item.identifier,
            name = item.name,
            count = item.count,
            is_chosen = is_chosen,
            label = is_chosen and (M.CHOSEN_PREFIX .. base_label) or base_label,
        }
    end
    return buttons
end

-- U4: Send is offered for a single-slot turret with no bot gunner and a chosen type not currently held by its loader.
function M.is_send_offered(entry, manned_kind)
    if type(entry) ~= "table" or entry.loader_name == nil or entry.capacity ~= 1 then
        return false
    end
    if manned_kind == "bot" then
        return false
    end
    local wanted = logic.normalize_identifier(entry.wanted)
    if wanted == nil then
        return false
    end
    return not logic.has_wanted_loaded(wanted, entry.contained or {})
end

-- U2-U4, Q7, Q8, Q11: builds one UI row model from a turret entry and sorted {id, name, label} bots.
function M.build_row(entry, sorted_bots)
    local bots = type(sorted_bots) == "table" and sorted_bots or {}
    local index = entry.index
    local turret_name = non_empty(entry.turret_name) and entry.turret_name or "turret"
    local show_buttons = entry.loader_name ~= nil and entry.capacity == 1
    local loader_state = M.format_loader_state(entry)
    local wanted = logic.normalize_identifier(entry.wanted)
    local choice_text = wanted ~= nil and (non_empty(entry.wanted_name) and entry.wanted_name or wanted) or "none"
    local manned_text, manned_kind = M.format_manned(entry.manned_by)
    local swap_state = M.format_swap_state(entry)
    local ammo_buttons = M.build_ammo_buttons(entry)
    local show_send = M.is_send_offered(entry, manned_kind)
    local send_bots = {}
    if show_send then
        for i = 1, #bots do
            send_bots[i] = bots[i]
        end
    end
    local header_text = string.format("[%d] %s | manned: %s", index or 0, turret_name, manned_text)
    if swap_state ~= "" then
        header_text = header_text .. " | " .. swap_state
    end
    local detail_text = string.format("%s | choice: %s", loader_state, choice_text)
    return {
        index = index,
        turret_id = entry.turret_id,
        turret_name = turret_name,
        loader_state = loader_state,
        wanted = wanted,
        choice_text = choice_text,
        manned_kind = manned_kind,
        manned_text = manned_text,
        swap_state = swap_state,
        show_buttons = show_buttons,
        ammo_buttons = ammo_buttons,
        clear_enabled = show_buttons and wanted ~= nil,
        show_send = show_send,
        send_bots = send_bots,
        send_enabled = show_send and #send_bots > 0 and swap_state == "",
        header_text = header_text,
        detail_text = detail_text,
    }
end

-- U2-U4: builds the ordered row list from a { turrets, bots } payload (list_data or the scan's published table).
function M.build_rows(list_data)
    if type(list_data) ~= "table" or type(list_data.turrets) ~= "table" then
        return {}
    end
    local sorted_bots = M.sort_bots(list_data.bots)
    local rows = {}
    for i, entry in ipairs(list_data.turrets) do
        rows[i] = M.build_row(entry, sorted_bots)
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

-- U5 & Q6: builds footer text from the last action result, disabled flag, and last max_events (default 5) events.
function M.build_footer(last_result, events, max_events, swap_disabled)
    local limit = type(max_events) == "number" and max_events or M.MAX_FOOTER_EVENTS
    local result_text = non_empty(last_result) and ("Result: " .. last_result) or "Result: -"
    if swap_disabled == true then
        result_text = result_text .. " | swap logic disabled this round"
    end
    local recent = {}
    local r_count = 0
    if type(events) == "table" and limit > 0 then
        local total = #events
        local start_i = math.max(1, total - limit + 1)
        for i = start_i, total do
            local ev = events[i]
            if type(ev) == "table" then
                r_count = r_count + 1
                recent[r_count] = string.format(
                    "[%.1fs %s] %s",
                    type(ev.at) == "number" and ev.at or 0,
                    tostring(ev.kind or "event"),
                    tostring(ev.message or "")
                )
            end
        end
    end
    return {
        result_text = result_text,
        events = recent,
        events_text = r_count > 0 and table.concat(recent, "\n") or "No recent events.",
    }
end

-- F1: two row models share one widget structure when turret id, index, show_buttons, show_send,
-- ordered ammo identifiers, and ordered send-bot ids and labels all match.
function M.is_same_row_structure(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then
        return false
    end
    if a.turret_id ~= b.turret_id or a.index ~= b.index then
        return false
    end
    if (a.show_buttons == true) ~= (b.show_buttons == true) then
        return false
    end
    if (a.show_send == true) ~= (b.show_send == true) then
        return false
    end
    local ab_a = a.ammo_buttons or {}
    local ab_b = b.ammo_buttons or {}
    local ab_len = #ab_a
    if ab_len ~= #ab_b then
        return false
    end
    for i = 1, ab_len do
        if ab_a[i].identifier ~= ab_b[i].identifier then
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

-- F1: two ordered row lists share one widget structure when every row matches in order.
function M.is_same_list_structure(a_rows, b_rows)
    if type(a_rows) ~= "table" or type(b_rows) ~= "table" then
        return false
    end
    local n = #a_rows
    if n ~= #b_rows then
        return false
    end
    for i = 1, n do
        if not M.is_same_row_structure(a_rows[i], b_rows[i]) then
            return false
        end
    end
    return true
end

return M
