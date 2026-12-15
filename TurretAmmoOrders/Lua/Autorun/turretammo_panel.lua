-- Turret Ammo Orders: in-game picker panel (client, singleplayer only).
-- Thin GUI glue over the pure row model (Lua/TurretAmmoOrders/panel_model.lua) and the shared
-- TurretAmmoOrders API (Lua/Autorun/turretammo.lua). Implements in-place updates (F1), top-down
-- Recalculate on rebuild (F2), budgeted resumable refreshes (F3-F4), instant clicks (F5),
-- fast reopen (closing stops its own pass; with no gunner waiting on a count there is no work
-- while closed, F6/H7), and close-time evidence logging (F7).
-- Re-running on cl_reloadlua cleans up via "stop" and rebuilds cleanly from scratch.

-- U1: singleplayer only; register nothing on a multiplayer client or dedicated server.
if not CLIENT or SERVER or Game == nil or Game.IsMultiplayer or not Game.IsSingleplayer then
    return
end

local ok_logic, logic = pcall(require, "TurretAmmoOrders.logic")
if not ok_logic or type(logic) ~= "table" then
    print("[TurretAmmoOrders] panel off: could not load TurretAmmoOrders.logic: " .. tostring(logic))
    return
end

local ok_model, panel_model = pcall(require, "TurretAmmoOrders.panel_model")
if not ok_model or type(panel_model) ~= "table" then
    print("[TurretAmmoOrders] panel off: could not load TurretAmmoOrders.panel_model: " .. tostring(panel_model))
    return
end

if type(TurretAmmoOrders) ~= "table" then
    print("[TurretAmmoOrders] panel off: shared TurretAmmoOrders API not available")
    return
end

local api = TurretAmmoOrders

local PREFIX = "[TurretAmmoOrders] "
local PACKAGE_NAME = "Turret Ammo Orders"
local SETTING_NAME = "PanelKey"
local PAUSE_SETTING_NAME = "PauseOnOpen"
local TITLE_DEFAULT = "Turret Ammo Orders"
local TITLE_KEY_NOTE = "key setting unavailable: using F6"
local TITLE_PAUSE_UNAVAILABLE_NOTE = "pause unavailable"
local TITLE_PAUSE_FAILED_NOTE = "pause failed"
local READING_TEXT = "Reading turrets..."
local EMPTY_TEXT = "No turrets found on main submarine."
local THINK_HOOK_ID = "turretammo.panel.think"
local ROUND_END_HOOK_ID = "turretammo.panel.roundend"
local STOP_HOOK_ID = "turretammo.panel.stop"
local GAMESCREEN_PATCH_ID = "turretammo.panel.gamescreen"
local ESCAPE_PATCH_ID = "turretammo.panel.escape"

local key_setting = nil
local pause_setting = nil
-- K3: true while the game is paused because this panel paused it.
local paused_by_panel = false
-- L5: true when PauseOnOpen was wanted on open (or unreadable) and pausing failed.
local pause_failed = false
local panel_frame = nil
local panel_open = false
local title_block = nil
local shown_title = nil
local list_box = nil
local result_block = nil
local shown_result_text = nil
local events_block = nil
local shown_events_text = nil
local list_mode = "none" -- "none" | "reading" | "error" | "empty" | "rows"
local placeholder_tb = nil
local shown_placeholder_text = nil
local rendered_rows = {}
local rendered_models = {}
local rendered_count = 0
local active_dropdowns = {}
local active_dropdown_count = 0
local pending_apply = nil
-- F3: a finished pass waits here and is drawn in later thinks, a few rows at a time, never in the think that scanned.
local queued_data = nil
local queued_rows = nil
local queued_next = 1
local ROWS_PER_THINK = 4
local selected_bots = {}
local last_result = ""
local last_status_events = {}
local last_swap_disabled = false
local escape_patch_active = false
-- True when the game routed this frame's Escape to GUI.TogglePauseMenu (set by the Before patch, cleared each think).
local escape_routed = false
-- True when input was blocked at the end of the previous think (Q10: Esc closing chat/text box does not close panel).
local prev_input_blocked = false
local gamescreen_patch_active = false
local error_times = {}

-- F7 session evidence counters (reset on each open_panel, logged on close_panel).
local session_worst_ms = 0
local session_steps = 0
local session_last_items = 0
local session_rebuilds = 0

local function log_line(message)
    print(PREFIX .. tostring(message))
end

local function get_real_clock()
    if type(api.clock) == "function" then
        return api.clock()
    end
    return os.clock()
end

local function get_wall_time()
    if Timer ~= nil and Timer.GetTime ~= nil then
        local ok, t = pcall(Timer.GetTime)
        if ok and type(t) == "number" then
            return t
        end
    end
    return get_real_clock()
end

local function first_error_line(err)
    return string.match(tostring(err), "^[^\r\n]*") or ""
end

-- Q2: rate-limited at once per 10 s (logic.ERROR_INTERVAL), not session-deduplicated.
local function log_panel_error(context, err)
    local first = first_error_line(err)
    local key = context .. ": " .. first
    if logic.is_report_due(error_times, key, get_wall_time(), logic.ERROR_INTERVAL) then
        log_line("panel error (" .. context .. "): " .. first)
    end
    return first
end

local function panel_title()
    local key_note = key_setting == nil and TITLE_KEY_NOTE or nil
    local pause_note = nil
    if pause_setting == nil then
        pause_note = TITLE_PAUSE_UNAVAILABLE_NOTE
    elseif pause_failed then
        pause_note = TITLE_PAUSE_FAILED_NOTE
    end
    if key_note ~= nil and pause_note ~= nil then
        return TITLE_DEFAULT .. " (" .. key_note .. "; " .. pause_note .. ")"
    elseif key_note ~= nil then
        return TITLE_DEFAULT .. " (" .. key_note .. ")"
    elseif pause_note ~= nil then
        return TITLE_DEFAULT .. " (" .. pause_note .. ")"
    end
    return TITLE_DEFAULT
end

local function record_step_time(start_t)
    local ms = (get_real_clock() - start_t) * 1000
    if ms < 0 then
        ms = 0
    end
    session_steps = session_steps + 1
    if ms > session_worst_ms then
        session_worst_ms = ms
    end
end

-- Safe iterator for C# IEnumerable or Lua tables (never uses pairs on C# collections).
local function each(collection)
    if collection == nil then
        error("collection is nil", 2)
    end
    if type(collection) == "table" then
        local k, v
        return function()
            k, v = next(collection, k)
            return v
        end
    end
    return collection
end

local function is_round_running()
    local ok, started = pcall(function()
        return Game ~= nil and Game.RoundStarted == true
    end)
    return ok and started == true
end

local function is_input_blocked()
    local ok, blocked = pcall(function()
        if GUI == nil then
            return true
        end
        if GUI.KeyboardDispatcher ~= nil and GUI.KeyboardDispatcher.Subscriber ~= nil then
            return true
        end
        if GUI.InputBlockingMenuOpen == true or GUI.PauseMenuOpen == true or GUI.SettingsMenuOpen == true then
            return true
        end
        return false
    end)
    if not ok then
        return true
    end
    return blocked == true
end

local function is_escape_hit()
    if PlayerInput == nil or Keys == nil then
        return false
    end
    local ok, hit = pcall(function()
        return PlayerInput.KeyHit(Keys.Escape) == true
    end)
    return ok and hit == true
end

local function is_toggle_key_hit()
    if key_setting ~= nil then
        local ok, hit = pcall(function()
            return key_setting:IsHit() == true
        end)
        if ok then
            return hit == true
        end
        local first = log_panel_error("PanelKey.IsHit", hit)
        last_result = "panel error (PanelKey.IsHit): " .. first
        key_setting = nil
        if title_block ~= nil then
            local new_title = panel_title()
            if shown_title ~= new_title then
                pcall(function() title_block.Text = new_title end)
                shown_title = new_title
            end
        end
    end
    if PlayerInput == nil or Keys == nil then
        return false
    end
    local ok, hit = pcall(function()
        return PlayerInput.KeyHit(Keys.F6) == true
    end)
    return ok and hit == true
end

local function find_package()
    if ConfigService == nil or ContentPackageManager == nil then
        error("Mod Settings ConfigService unavailable", 0)
    end
    for pkg in each(ContentPackageManager.EnabledPackages.All) do
        if pkg ~= nil and pkg.Name == PACKAGE_NAME then
            return pkg
        end
    end
    error("package " .. PACKAGE_NAME .. " not found", 0)
end

local function get_setting(kind, package, name)
    if kind == nil then
        error("Mod Settings type unavailable", 0)
    end
    local found, setting = ConfigService.TryGetConfig(kind, package, name)
    if not found or setting == nil then
        error("setting " .. name .. " not found", 0)
    end
    return setting
end

local function load_key_setting(package)
    local setting = get_setting(SettingControl, package, SETTING_NAME)
    -- Poll once at load time to verify the setting is usable (Hold Fire pattern).
    setting:IsHit()
    return setting
end

-- K1 & L5: read each time the panel opens, so a change on the Mod Settings page counts from the next open.
local function is_pause_wanted()
    if pause_setting == nil then
        return false
    end
    local ok, value = pcall(function() return pause_setting.Value end)
    if not ok then
        pause_failed = true
        log_panel_error("PauseOnOpen", value)
        return false
    end
    return value == true
end

-- L4: Character.Controlled (BarotraumaClient/ClientSource/Characters/Character.cs:52).
local function has_controlled_character()
    if Character == nil then
        return false
    end
    local ok, controlled = pcall(function() return Character.Controlled end)
    return ok and controlled ~= nil
end

-- K2 & L4: DebugConsole.Paused is the field behind the game's own offline `pause` command; GameMain.Update turns it
-- into the real pause every frame. A pause that is already on belongs to someone else and is left alone. Does nothing
-- (not an error, no log line) when Character.Controlled is nil.
local function pause_game()
    if paused_by_panel or (Game ~= nil and Game.IsMultiplayer) or not is_pause_wanted() then
        return
    end
    if not has_controlled_character() then
        return
    end
    local ok, err = pcall(function()
        local debug_console = LuaUserData.CreateStatic("Barotrauma.DebugConsole")
        if debug_console.Paused ~= true then
            debug_console.Paused = true
            paused_by_panel = true
        end
    end)
    if not ok then
        pause_failed = true
        log_panel_error("pause", err)
    end
end

-- K3: lifts only the pause this panel made.
local function unpause_game()
    if not paused_by_panel then
        return
    end
    paused_by_panel = false
    local ok, err = pcall(function()
        LuaUserData.CreateStatic("Barotrauma.DebugConsole").Paused = false
    end)
    if not ok then
        log_panel_error("unpause", err)
    end
end

local function reset_list_widget_state()
    list_mode = "none"
    placeholder_tb = nil
    shown_placeholder_text = nil
    rendered_rows = {}
    rendered_models = {}
    rendered_count = 0
    active_dropdowns = {}
    active_dropdown_count = 0
    pending_apply = nil
    queued_data = nil
    queued_rows = nil
    queued_next = 1
end

local function close_panel()
    local was_open = panel_open
    local worst_ms = session_worst_ms
    local steps = session_steps
    local last_items = session_last_items
    local rebuilds = session_rebuilds
    local frame = panel_frame

    panel_open = false
    panel_frame = nil
    title_block = nil
    shown_title = nil
    list_box = nil
    result_block = nil
    shown_result_text = nil
    events_block = nil
    shown_events_text = nil
    prev_input_blocked = false
    pause_failed = false
    unpause_game()
    reset_list_widget_state()

    if frame ~= nil then
        pcall(function()
            if frame.ClearChildren ~= nil then
                frame.ClearChildren()
            end
            if frame.Parent ~= nil then
                frame.Parent.RemoveChild(frame)
            end
        end)
    end
    if type(api.panel_pause) == "function" then
        pcall(api.panel_pause)
    end
    -- F7: evidence line printed whenever an open panel closes.
    if was_open then
        local rebuild_word = rebuilds == 1 and "rebuild" or "rebuilds"
        log_line(string.format(
            "panel closed: worst step %.1f ms, %d steps, %d items, %d %s",
            worst_ms, steps, last_items, rebuilds, rebuild_word
        ))
    end
end

-- Q2: keep the first line of the last panel error so it shows in the footer result on the next open.
local function handle_gui_failure(context, err)
    local first = log_panel_error(context, err)
    last_result = "panel error (" .. context .. "): " .. first
    close_panel()
end

local function is_any_dropdown_open()
    for i = 1, active_dropdown_count do
        local dd = active_dropdowns[i]
        local ok, dropped = pcall(function() return dd.Dropped == true end)
        if ok and dropped == true then
            return true
        end
    end
    return false
end

local function update_title_and_footer()
    if title_block ~= nil then
        local new_title = panel_title()
        if shown_title ~= new_title then
            title_block.Text = new_title
            shown_title = new_title
        end
    end
    local footer = panel_model.build_footer(
        last_result, last_status_events, panel_model.MAX_FOOTER_EVENTS, last_swap_disabled
    )
    if result_block ~= nil and shown_result_text ~= footer.result_text then
        result_block.Text = footer.result_text
        shown_result_text = footer.result_text
    end
    if events_block ~= nil and shown_events_text ~= footer.events_text then
        events_block.Text = footer.events_text
        shown_events_text = footer.events_text
    end
end

local function read_status()
    local ok_status, status_res = api.status_data()
    if ok_status and type(status_res) == "table" then
        last_status_events = status_res.events or {}
        last_swap_disabled = status_res.disabled == true
    else
        last_status_events = {}
        last_swap_disabled = false
    end
    return ok_status, status_res
end

local refresh_after_click

-- Q3 & F5: an API throw on a click logs one line, shows "<action> error: <first line>" in the footer,
-- keeps the panel open, and refreshes that row in the same tick with no item scan.
local function run_action(context, turret_id, fn)
    local ok_call, action_ok, message = pcall(fn)
    if not ok_call then
        local first = log_panel_error(context, action_ok)
        last_result = context .. " error: " .. first
    elseif message ~= nil then
        last_result = tostring(message)
    elseif action_ok == false then
        last_result = context .. " failed"
    end
    local ok_ref, ref_err = pcall(refresh_after_click, turret_id)
    if not ok_ref then
        handle_gui_failure("refresh after " .. context, ref_err)
    end
end

local function build_row_widgets(parent_rt, row)
    local row_height_rel = 0.14
    if row.show_buttons and row.show_send then
        row_height_rel = 0.28
    elseif row.show_buttons then
        row_height_rel = 0.21
    end

    local row_frame = GUI.Frame(
        GUI.RectTransform(Vector2(1.0, row_height_rel), parent_rt),
        "ListBoxElement"
    )
    row_frame.CanBeFocused = false

    local row_layout = GUI.LayoutGroup(
        GUI.RectTransform(Vector2(0.96, 0.90), row_frame.RectTransform, GUI.Anchor.Center),
        false
    )
    row_layout.Stretch = true
    row_layout.RelativeSpacing = 0.04

    local header_h = row.show_buttons and (row.show_send and 0.22 or 0.28) or 0.48
    local detail_h = row.show_buttons and (row.show_send and 0.22 or 0.28) or 0.48

    local header_tb = GUI.TextBlock(
        GUI.RectTransform(Vector2(1.0, header_h), row_layout.RectTransform),
        row.header_text,
        nil,
        GUI.Style.Font,
        GUI.Alignment.CenterLeft,
        false
    )
    header_tb.CanBeFocused = false
    pcall(function() header_tb.OverflowClip = true end)

    local detail_tb = GUI.TextBlock(
        GUI.RectTransform(Vector2(1.0, detail_h), row_layout.RectTransform),
        row.detail_text,
        nil,
        GUI.Style.SmallFont or GUI.Style.Font,
        GUI.Alignment.CenterLeft,
        false
    )
    detail_tb.CanBeFocused = false
    pcall(function() detail_tb.OverflowClip = true end)

    local btn_row = nil
    local ammo_widgets = {}
    local ammo_widget_count = 0
    local clear_btn = nil
    local clear_enabled = false
    local row_turret_id = row.turret_id
    local row_index = row.index

    if row.show_buttons then
        local btn_h = row.show_send and 0.26 or 0.40
        btn_row = GUI.LayoutGroup(
            GUI.RectTransform(Vector2(1.0, btn_h), row_layout.RectTransform),
            true,
            GUI.Anchor.CenterLeft
        )
        btn_row.Stretch = true
        btn_row.RelativeSpacing = 0.01

        local ammo_count = #row.ammo_buttons
        local clear_w = 0.14
        local ammo_area_w = 1.0 - clear_w
        if ammo_count > 0 then
            local each_w = ammo_area_w / ammo_count
            for _, spec in ipairs(row.ammo_buttons) do
                local ammo_id = spec.identifier
                local is_chosen = spec.is_chosen == true
                local btn = GUI.Button(
                    GUI.RectTransform(Vector2(each_w, 1.0), btn_row.RectTransform),
                    spec.label,
                    GUI.Alignment.Center,
                    "GUIButtonSmall"
                )
                btn.Selected = is_chosen
                pcall(function() btn.TextBlock.OverflowClip = true end)
                btn.OnClicked = function()
                    local opts = row_turret_id ~= nil and { turret_id = row_turret_id } or nil
                    run_action("set", row_turret_id, function()
                        return api.set(row_index, ammo_id, opts)
                    end)
                    return true
                end
                ammo_widget_count = ammo_widget_count + 1
                ammo_widgets[ammo_widget_count] = {
                    btn = btn,
                    label = spec.label,
                    selected = is_chosen,
                }
            end
        else
            local none_tb = GUI.TextBlock(
                GUI.RectTransform(Vector2(ammo_area_w, 1.0), btn_row.RectTransform),
                "No ammo aboard",
                nil,
                GUI.Style.SmallFont or GUI.Style.Font,
                GUI.Alignment.CenterLeft,
                false
            )
            none_tb.CanBeFocused = false
        end

        clear_enabled = row.clear_enabled == true
        clear_btn = GUI.Button(
            GUI.RectTransform(Vector2(clear_w, 1.0), btn_row.RectTransform),
            "Clear",
            GUI.Alignment.Center,
            "GUIButtonSmall"
        )
        clear_btn.Enabled = clear_enabled
        clear_btn.OnClicked = function()
            local opts = row_turret_id ~= nil and { turret_id = row_turret_id } or nil
            run_action("clear", row_turret_id, function()
                return api.clear(row_index, opts)
            end)
            return true
        end
    end

    local send_row = nil
    local send_dd = nil
    local dd_enabled = false
    local send_btn = nil
    local send_enabled = false
    local turret_key = row_turret_id ~= nil and row_turret_id or row_index

    if row.show_send then
        send_row = GUI.LayoutGroup(
            GUI.RectTransform(Vector2(1.0, 0.26), row_layout.RectTransform),
            true,
            GUI.Anchor.CenterLeft
        )
        send_row.Stretch = true
        send_row.RelativeSpacing = 0.02

        local sel_idx, sel_bot = panel_model.pick_selected_bot(row.send_bots, selected_bots[turret_key])
        if sel_bot ~= nil then
            selected_bots[turret_key] = sel_bot.id
        else
            selected_bots[turret_key] = nil
        end

        local elem_count = math.min(6, math.max(2, #row.send_bots))
        send_dd = GUI.DropDown(
            GUI.RectTransform(Vector2(0.76, 1.0), send_row.RectTransform),
            sel_bot ~= nil and sel_bot.label or "No bots",
            elem_count
        )
        for _, bot in ipairs(row.send_bots) do
            send_dd.AddItem(bot.label, bot.id)
        end
        if sel_idx ~= nil then
            send_dd.Select(sel_idx - 1)
        end
        dd_enabled = row.send_enabled == true
        send_dd.ButtonEnabled = dd_enabled
        send_dd.OnSelected = function(_, obj)
            local id = tonumber(obj)
            if id ~= nil then
                selected_bots[turret_key] = id
            end
            return true
        end
        active_dropdown_count = active_dropdown_count + 1
        active_dropdowns[active_dropdown_count] = send_dd

        send_enabled = row.send_enabled == true
        send_btn = GUI.Button(
            GUI.RectTransform(Vector2(0.22, 1.0), send_row.RectTransform),
            "Send",
            GUI.Alignment.Center,
            "GUIButtonSmall"
        )
        send_btn.Enabled = send_enabled
        send_btn.OnClicked = function()
            local chosen_id = selected_bots[turret_key]
            if chosen_id == nil then
                chosen_id = tonumber(send_dd.SelectedData)
            end
            if chosen_id == nil and row.send_bots[1] ~= nil then
                chosen_id = row.send_bots[1].id
            end
            local opts = row_turret_id ~= nil and { turret_id = row_turret_id } or nil
            run_action("send", row_turret_id, function()
                return api.send(chosen_id, row_index, opts)
            end)
            return true
        end
    end

    return {
        row_frame = row_frame,
        row_layout = row_layout,
        btn_row = btn_row,
        send_row = send_row,
        header_tb = header_tb,
        header_text = row.header_text,
        detail_tb = detail_tb,
        detail_text = row.detail_text,
        ammo_widgets = ammo_widgets,
        ammo_widget_count = ammo_widget_count,
        clear_btn = clear_btn,
        clear_enabled = clear_enabled,
        send_dd = send_dd,
        dd_enabled = dd_enabled,
        send_btn = send_btn,
        send_enabled = send_enabled,
        turret_key = turret_key,
    }
end

-- F1: update an existing row's widgets in place, writing each property only when its value changed.
local function update_row_in_place(entry, row)
    if entry.header_text ~= row.header_text then
        entry.header_tb.Text = row.header_text
        entry.header_text = row.header_text
    end
    if entry.detail_text ~= row.detail_text then
        entry.detail_tb.Text = row.detail_text
        entry.detail_text = row.detail_text
    end
    if row.show_buttons then
        for i = 1, entry.ammo_widget_count do
            local spec = row.ammo_buttons[i]
            local w = entry.ammo_widgets[i]
            if w.label ~= spec.label then
                w.btn.Text = spec.label
                w.label = spec.label
            end
            local chosen = spec.is_chosen == true
            if w.selected ~= chosen then
                w.btn.Selected = chosen
                w.selected = chosen
            end
        end
        local clear_en = row.clear_enabled == true
        if entry.clear_btn ~= nil and entry.clear_enabled ~= clear_en then
            entry.clear_btn.Enabled = clear_en
            entry.clear_enabled = clear_en
        end
    end
    if row.show_send then
        local send_en = row.send_enabled == true
        if entry.send_dd ~= nil then
            if entry.dd_enabled ~= send_en then
                entry.send_dd.ButtonEnabled = send_en
                entry.dd_enabled = send_en
            end
            local sel_idx, sel_bot = panel_model.pick_selected_bot(row.send_bots, selected_bots[entry.turret_key])
            if sel_bot ~= nil then
                selected_bots[entry.turret_key] = sel_bot.id
                local ok_drop, dropped = pcall(function() return entry.send_dd.Dropped == true end)
                if not (ok_drop and dropped == true) then
                    local ok_cur, cur_data = pcall(function() return entry.send_dd.SelectedData end)
                    if ok_cur and cur_data ~= sel_bot.id then
                        entry.send_dd.Select(sel_idx - 1)
                    end
                end
            else
                selected_bots[entry.turret_key] = nil
            end
        end
        if entry.send_btn ~= nil and entry.send_enabled ~= send_en then
            entry.send_btn.Enabled = send_en
            entry.send_enabled = send_en
        end
    end
end

local function show_placeholder(mode, message)
    if list_box == nil then
        return
    end
    if list_mode == mode and placeholder_tb ~= nil then
        if shown_placeholder_text ~= message then
            placeholder_tb.Text = message
            shown_placeholder_text = message
        end
        return
    end
    list_box.Content.ClearChildren()
    reset_list_widget_state()
    local tb = GUI.TextBlock(
        GUI.RectTransform(Vector2(1.0, 0.16), list_box.Content.RectTransform),
        message,
        nil,
        GUI.Style.Font,
        GUI.Alignment.Center,
        true
    )
    tb.CanBeFocused = false
    list_mode = mode
    placeholder_tb = tb
    shown_placeholder_text = message
    pcall(function()
        list_box.UpdateScrollBarSize()
        list_box.RecalculateChildren()
    end)
end

-- F2: rebuild the list and lay out every created GUILayoutGroup top-down via Recalculate() in the same tick.
local function rebuild_list_rows(rows)
    local prev_scroll = 0
    local ok_sc, sc = pcall(function() return list_box.BarScroll end)
    if ok_sc and type(sc) == "number" then
        prev_scroll = sc
    end

    list_box.Content.ClearChildren()
    reset_list_widget_state()

    local count = #rows
    for i = 1, count do
        rendered_rows[i] = build_row_widgets(list_box.Content.RectTransform, rows[i])
        rendered_models[i] = rows[i]
    end
    rendered_count = count
    list_mode = "rows"

    pcall(function()
        list_box.UpdateScrollBarSize()
        list_box.RecalculateChildren()
    end)

    -- F2: every layout group created is laid out top-down after its children exist and its parent has its size.
    for i = 1, count do
        local entry = rendered_rows[i]
        entry.row_layout.Recalculate()
        if entry.btn_row ~= nil then
            entry.btn_row.Recalculate()
        end
        if entry.send_row ~= nil then
            entry.send_row.Recalculate()
        end
    end

    pcall(function()
        list_box.BarScroll = prev_scroll
    end)
    session_rebuilds = session_rebuilds + 1
end

local function apply_list_state(mode, rows, message, force)
    if panel_frame == nil or list_box == nil then
        return
    end
    if mode == "rows" then
        if list_mode == "rows" and panel_model.is_same_list_structure(rendered_models, rows) then
            -- F1: same structure -> update existing widgets in place, zero widgets created or cleared.
            for i = 1, rendered_count do
                update_row_in_place(rendered_rows[i], rows[i])
                rendered_models[i] = rows[i]
            end
            pending_apply = nil
            return
        end
        -- F2: structure change waits while a dropdown is open, except after the player's own click.
        if not force and is_any_dropdown_open() then
            pending_apply = { mode = "rows", rows = rows }
            return
        end
        rebuild_list_rows(rows)
        pending_apply = nil
        return
    end

    if list_mode == mode and placeholder_tb ~= nil then
        show_placeholder(mode, message)
        pending_apply = nil
        return
    end
    if not force and is_any_dropdown_open() then
        pending_apply = { mode = mode, message = message }
        return
    end
    show_placeholder(mode, message)
    pending_apply = nil
end

local function apply_list_data(ok_list, list_res, force)
    if not ok_list or type(list_res) ~= "table" then
        apply_list_state("error", nil, tostring(list_res or "No submarine loaded."), force)
        return
    end
    local rows = panel_model.build_rows(list_res)
    if #rows == 0 then
        apply_list_state("empty", nil, EMPTY_TEXT, force)
        return
    end
    apply_list_state("rows", rows, nil, force)
end

refresh_after_click = function(turret_id)
    if panel_frame == nil or list_box == nil then
        return
    end
    local start_t = get_real_clock()
    -- The click draws every row from the published data, which already holds anything still queued.
    queued_data = nil
    queued_rows = nil
    read_status()
    local ok_list, list_res = api.panel_refresh_row(turret_id)
    if ok_list and list_res == nil then
        apply_list_state("reading", nil, READING_TEXT, true)
    else
        apply_list_data(ok_list, list_res, true)
    end
    update_title_and_footer()
    record_step_time(start_t)
end

-- F3: draws a finished pass outside the scan's think. The first call builds the row models and handles a structure
-- change (one full rebuild, F2); later calls update up to ROWS_PER_THINK rows in place.
local function step_queued_rows()
    if queued_data ~= nil then
        local data = queued_data
        queued_data = nil
        local rows = panel_model.build_rows(data)
        if list_mode == "rows" and #rows > 0 and panel_model.is_same_list_structure(rendered_models, rows) then
            queued_rows = rows
            queued_next = 1
        elseif #rows == 0 then
            apply_list_state("empty", nil, EMPTY_TEXT, false)
        else
            apply_list_state("rows", rows, nil, false)
        end
        update_title_and_footer()
        return
    end
    local last = math.min(queued_next + ROWS_PER_THINK - 1, rendered_count)
    for i = queued_next, last do
        update_row_in_place(rendered_rows[i], queued_rows[i])
        rendered_models[i] = queued_rows[i]
    end
    queued_next = last + 1
    if queued_next > rendered_count then
        queued_rows = nil
    end
end

local function step_refresh()
    if panel_frame == nil or list_box == nil then
        return
    end
    local start_t = get_real_clock()
    local did_work = false

    -- Apply a deferred structure change as soon as all dropdowns close (F2).
    if pending_apply ~= nil and not is_any_dropdown_open() then
        local deferred = pending_apply
        pending_apply = nil
        apply_list_state(deferred.mode, deferred.rows, deferred.message, false)
        did_work = true
    end

    if queued_data ~= nil or queued_rows ~= nil then
        step_queued_rows()
        record_step_time(start_t)
        return
    end

    local res = api.panel_step(read_status)
    if type(res) == "table" then
        if type(res.items_in_pass) == "number" then
            session_last_items = res.items_in_pass
        end
        if res.did_work then
            did_work = true
        end
        if res.state == "error" then
            read_status()
            apply_list_state("error", nil, tostring(res.error or "No submarine loaded."), false)
            update_title_and_footer()
            did_work = true
        elseif res.completed == true and res.data ~= nil then
            -- H4: the finished pass is newer than any deferred structure change, so that change is dropped.
            queued_data = res.data
            pending_apply = nil
            did_work = true
        end
    end

    if did_work then
        record_step_time(start_t)
    end
end

local function open_panel()
    close_panel()
    if GUI == nil or GUI.Screen == nil or GUI.Screen.Selected == nil
        or GUI.Screen.Selected.Frame == nil then
        return false
    end
    local ok, err = pcall(function()
        session_worst_ms = 0
        session_steps = 0
        session_last_items = 0
        session_rebuilds = 0
        local open_start_t = get_real_clock()

        local parent_rect = GUI.Screen.Selected.Frame.RectTransform
        local frame = GUI.Frame(
            GUI.RectTransform(Vector2(0.58, 0.72), parent_rect, GUI.Anchor.Center)
        )
        frame.CanBeFocused = true
        panel_frame = frame

        local root = GUI.LayoutGroup(
            GUI.RectTransform(Vector2(0.94, 0.94), frame.RectTransform, GUI.Anchor.Center),
            false
        )
        root.Stretch = true
        root.RelativeSpacing = 0.015

        local header = GUI.LayoutGroup(
            GUI.RectTransform(Vector2(1.0, 0.08), root.RectTransform),
            true,
            GUI.Anchor.CenterLeft
        )
        header.Stretch = true

        local initial_title = panel_title()
        title_block = GUI.TextBlock(
            GUI.RectTransform(Vector2(0.84, 1.0), header.RectTransform),
            initial_title,
            nil,
            GUI.Style.SubHeadingFont or GUI.Style.Font,
            GUI.Alignment.CenterLeft,
            false
        )
        title_block.CanBeFocused = false
        shown_title = initial_title

        local close_btn = GUI.Button(
            GUI.RectTransform(Vector2(0.16, 1.0), header.RectTransform),
            "Close",
            GUI.Alignment.Center,
            "GUIButtonSmall"
        )
        close_btn.OnClicked = function()
            close_panel()
            return true
        end

        list_box = GUI.ListBox(
            GUI.RectTransform(Vector2(1.0, 0.68), root.RectTransform)
        )

        local footer_group = GUI.LayoutGroup(
            GUI.RectTransform(Vector2(1.0, 0.22), root.RectTransform),
            false
        )
        footer_group.Stretch = true
        footer_group.RelativeSpacing = 0.02

        result_block = GUI.TextBlock(
            GUI.RectTransform(Vector2(1.0, 0.24), footer_group.RectTransform),
            "Result: -",
            nil,
            GUI.Style.Font,
            GUI.Alignment.CenterLeft,
            true
        )
        result_block.CanBeFocused = false
        shown_result_text = "Result: -"

        events_block = GUI.TextBlock(
            GUI.RectTransform(Vector2(1.0, 0.74), footer_group.RectTransform),
            "No recent events.",
            nil,
            GUI.Style.SmallFont or GUI.Style.Font,
            GUI.Alignment.TopLeft,
            true
        )
        events_block.CanBeFocused = false
        shown_events_text = "No recent events."

        -- F2: lay out root, header, and footer top-down in the same tick before first draw.
        root.Recalculate()
        header.Recalculate()
        footer_group.Recalculate()

        -- F6: first open shows "Reading turrets..." at once; reopen shows last known rows at once.
        local ok_snap, snap = api.panel_snapshot()
        if not ok_snap then
            read_status()
            apply_list_state("error", nil, tostring(snap or "No submarine loaded."), true)
        elseif snap ~= nil then
            read_status()
            if type(snap.items_in_pass) == "number" then
                session_last_items = snap.items_in_pass
            end
            apply_list_data(true, snap, true)
            record_step_time(open_start_t)
        else
            apply_list_state("reading", nil, READING_TEXT, true)
        end
        update_title_and_footer()
        panel_open = true

        -- Run the first budgeted step on initial open (a small sub finishes in one step;
        -- a large sub stops at the budget and keeps showing "Reading turrets..." until done).
        if list_mode == "reading" then
            step_refresh()
            if list_mode == "reading" and queued_data == nil then
                read_status()
                update_title_and_footer()
            end
        end
    end)
    if not ok then
        handle_gui_failure("open_panel", err)
        return false
    end
    pause_game()
    if pause_failed then
        pcall(update_title_and_footer)
    end
    return true
end

local function on_gamescreen_gui()
    if panel_frame == nil then
        return
    end
    local ok, err = pcall(function()
        panel_frame.AddToGUIUpdateList(false, 0)
    end)
    if not ok then
        handle_gui_failure("GameScreen.AddToGUIUpdateList", err)
    end
end

-- Escape closes the panel instead of opening the pause menu (Quartermaster tablet.lua pattern).
local function on_escape(_, ptable)
    escape_routed = true
    if panel_frame == nil then
        return
    end
    local ok, prevent = pcall(function()
        if GUI == nil or GUI.PauseMenuOpen == true or GUI.SettingsMenuOpen == true then
            return false
        end
        if not is_escape_hit() then
            return false
        end
        close_panel()
        return true
    end)
    if not ok then
        handle_gui_failure("Escape", prevent)
        return
    end
    if prevent == true and ptable ~= nil then
        -- Prevent the pause menu from opening on the same Escape press that closed this panel.
        ptable.PreventExecution = true
    end
end

local function on_think()
    local routed = escape_routed
    escape_routed = false
    local was_blocked = prev_input_blocked
    local ok, err = pcall(function()
        if panel_frame == nil then
            -- Closed: zero work beyond reading the toggle key (U1, F6).
            if is_toggle_key_hit() and is_round_running() and not is_input_blocked() then
                open_panel()
            end
            return
        end

        if not is_round_running() then
            close_panel()
            return
        end

        local blocked_now = is_input_blocked()
        -- Escape the game did not route to the pause menu (the player is on a periscope, has a container or
        -- the health window open: GameMain.cs:937-942) still closes the panel. Think runs after the game's own
        -- Escape handling, so `routed` says whether the Before patch already saw this press, and `was_blocked`
        -- (Q10) keeps an Escape that closed chat or a text box from also closing the panel.
        if not routed and not was_blocked and not blocked_now and is_escape_hit() and not is_any_dropdown_open() then
            close_panel()
            return
        end

        if is_toggle_key_hit() and not blocked_now then
            close_panel()
            return
        end

        step_refresh()
    end)
    if not ok then
        handle_gui_failure("think", err)
    end
    if panel_frame ~= nil then
        prev_input_blocked = is_input_blocked()
    else
        prev_input_blocked = false
    end
end

local function on_round_end()
    close_panel()
    last_result = ""
    selected_bots = {}
    error_times = {}
    last_status_events = {}
    last_swap_disabled = false
end

local function on_stop()
    close_panel()
    last_result = ""
    selected_bots = {}
    error_times = {}
    last_status_events = {}
    last_swap_disabled = false
    if gamescreen_patch_active then
        pcall(function()
            Hook.RemovePatch(
                GAMESCREEN_PATCH_ID, "Barotrauma.GameScreen", "AddToGUIUpdateList", Hook.HookMethodType.After
            )
        end)
        gamescreen_patch_active = false
    end
    if escape_patch_active then
        pcall(function()
            Hook.RemovePatch(
                ESCAPE_PATCH_ID, "Barotrauma.GUI", "TogglePauseMenu", {}, Hook.HookMethodType.Before
            )
        end)
        escape_patch_active = false
    end
end

-- Registration (U7: any panel setup failure logs one line and leaves console + swap logic working).
local ok_stop, stop_err = pcall(function()
    Hook.Add("stop", STOP_HOOK_ID, on_stop)
end)
if not ok_stop then
    log_line("panel off: could not register stop hook: " .. tostring(stop_err))
    return
end

local ok_package, package_or_err = pcall(find_package)
local ok_setting, loaded_key = ok_package, package_or_err
if ok_package then
    ok_setting, loaded_key = pcall(load_key_setting, package_or_err)
end
if ok_setting then
    key_setting = loaded_key
else
    log_line("panel key setting unavailable (" .. tostring(loaded_key) .. "); falling back to F6")
end

local ok_pause, loaded_pause = ok_package, package_or_err
if ok_package then
    ok_pause, loaded_pause = pcall(function()
        return get_setting(SettingBase ~= nil and SettingBase.Boolean or nil, package_or_err, PAUSE_SETTING_NAME)
    end)
end
if ok_pause then
    pause_setting = loaded_pause
else
    log_line("pause setting unavailable (" .. tostring(loaded_pause) .. "); the panel will not pause the game")
end

local ok_gs, gs_err = pcall(function()
    Hook.Patch(
        GAMESCREEN_PATCH_ID,
        "Barotrauma.GameScreen",
        "AddToGUIUpdateList",
        on_gamescreen_gui,
        Hook.HookMethodType.After
    )
end)
if not ok_gs then
    log_line("panel off: could not patch GameScreen.AddToGUIUpdateList: " .. tostring(gs_err))
    return
end
gamescreen_patch_active = true

local ok_esc, esc_err = pcall(function()
    Hook.Patch(
        ESCAPE_PATCH_ID,
        "Barotrauma.GUI",
        "TogglePauseMenu",
        {},
        on_escape,
        Hook.HookMethodType.Before
    )
end)
if ok_esc then
    escape_patch_active = true
else
    log_line("panel Escape patch unavailable (" .. tostring(esc_err) .. "); using think fallback")
end

local ok_hooks, hook_err = pcall(function()
    Hook.Add("roundEnd", ROUND_END_HOOK_ID, on_round_end)
    Hook.Add("think", THINK_HOOK_ID, on_think)
end)
if not ok_hooks then
    on_stop()
    log_line("panel off: could not register hooks: " .. tostring(hook_err))
    return
end

log_line("panel ready")
