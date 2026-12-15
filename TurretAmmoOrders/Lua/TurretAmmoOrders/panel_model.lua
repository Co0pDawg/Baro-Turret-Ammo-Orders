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
    if type(pct) ~= "number" then
        pct = entry.loaded_condition
    end
    if type(pct) == "number" then
        if pct < 0 then
            pct = 0
        elseif pct > 100 then
            pct = 100
        end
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

-- U4: living player-team bot names, sorted deterministically (case-insensitive, then exact).
function M.sort_bot_names(bots)
    local out = {}
    local count = 0
    if type(bots) == "table" then
        for _, bot in ipairs(bots) do
            local name = type(bot) == "string" and bot or (type(bot) == "table" and bot.name or nil)
            if non_empty(name) then
                local trimmed = logic.trim(name)
                if trimmed ~= "" then
                    count = count + 1
                    out[count] = trimmed
                end
            end
        end
    end
    table.sort(out, function(a, b)
        local la = string.lower(a)
        local lb = string.lower(b)
        if la ~= lb then
            return la < lb
        end
        return a < b
    end)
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
                    local existing = by_id[id]
                    if existing == nil then
                        by_id[id] = {
                            identifier = id,
                            name = non_empty(item.name) and item.name or id,
                            count = qty,
                        }
                    else
                        existing.count = existing.count + qty
                        if existing.name == id and non_empty(item.name) then
                            existing.name = item.name
                        end
                    end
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
    local contained = entry.contained
    if type(contained) ~= "table" then
        if entry.loaded_id ~= nil then
            contained = { { identifier = entry.loaded_id, condition = entry.loaded_condition } }
        else
            contained = {}
        end
    end
    return not logic.has_wanted_loaded(wanted, contained)
end

-- U2-U4: builds one UI row model from a turret entry and the sorted list of living player-team bot names.
function M.build_row(entry, sorted_bots)
    local bots = type(sorted_bots) == "table" and sorted_bots or {}
    local index = entry.index
    local turret_name = non_empty(entry.turret_name) and entry.turret_name or "turret"
    local is_single_slot = entry.loader_name ~= nil and entry.capacity == 1
    local is_multi_slot = entry.loader_name ~= nil and type(entry.capacity) == "number" and entry.capacity > 1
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
        is_single_slot = is_single_slot,
        is_multi_slot = is_multi_slot,
        show_buttons = is_single_slot,
        ammo_buttons = ammo_buttons,
        show_clear = is_single_slot,
        clear_enabled = is_single_slot and wanted ~= nil,
        show_send = show_send,
        send_bots = send_bots,
        send_enabled = show_send and #send_bots > 0,
        header_text = header_text,
        detail_text = detail_text,
    }
end

-- U2-U4: builds the ordered row list from TurretAmmoOrders.list_data() payload.
function M.build_rows(list_data)
    if type(list_data) ~= "table" or type(list_data.turrets) ~= "table" then
        return {}
    end
    local sorted_bots = M.sort_bot_names(list_data.bots)
    local rows = {}
    for i, entry in ipairs(list_data.turrets) do
        rows[i] = M.build_row(entry, sorted_bots)
    end
    return rows
end

-- Keeps a row's selected bot stable across refreshes: returns (1-based index, name) or (nil, nil).
function M.pick_selected_bot(send_bots, preferred_name)
    if type(send_bots) ~= "table" or #send_bots == 0 then
        return nil, nil
    end
    if non_empty(preferred_name) then
        local norm_pref = logic.normalize_identifier(preferred_name)
        for i, name in ipairs(send_bots) do
            if logic.normalize_identifier(name) == norm_pref then
                return i, name
            end
        end
    end
    return 1, send_bots[1]
end

-- U5: builds footer text from the last action result and the last max_events (default 5) events.
function M.build_footer(last_result, events, max_events)
    local limit = type(max_events) == "number" and max_events or M.MAX_FOOTER_EVENTS
    local result_text = non_empty(last_result) and ("Result: " .. last_result) or "Result: -"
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

return M
