-- Turret Ammo Orders: in-game picker panel (client, singleplayer only).
-- Thin GUI glue over the pure row model (Lua/TurretAmmoOrders/panel_model.lua) and the shared
-- TurretAmmoOrders API (Lua/Autorun/turretammo.lua). Re-running on cl_reloadlua cleans up via "stop"
-- and rebuilds cleanly from scratch.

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
local TITLE_DEFAULT = "Turret Ammo Orders"
local TITLE_KEY_FALLBACK = "Turret Ammo Orders (key setting unavailable: using F6)"
local REFRESH_INTERVAL = 1.0
local THINK_HOOK_ID = "turretammo.panel.think"
local ROUND_END_HOOK_ID = "turretammo.panel.roundend"
local STOP_HOOK_ID = "turretammo.panel.stop"
local GAMESCREEN_PATCH_ID = "turretammo.panel.gamescreen"
local ESCAPE_PATCH_ID = "turretammo.panel.escape"

local key_setting = nil
local panel_frame = nil
local title_block = nil
local list_box = nil
local result_block = nil
local events_block = nil
local active_dropdowns = {}
local selected_bots = {}
local last_result = ""
local last_refresh_time = nil
local escape_patch_active = false
-- True when the game routed this frame's Escape to GUI.TogglePauseMenu (set by the Before patch, cleared each think).
local escape_routed = false
-- True when input was blocked at the end of the previous think (Q10: Esc closing chat/text box does not close panel).
local prev_input_blocked = false
local gamescreen_patch_active = false
local error_times = {}

local function log_line(message)
    print(PREFIX .. tostring(message))
end

local function get_wall_time()
    if Timer ~= nil and Timer.GetTime ~= nil then
        local ok, t = pcall(Timer.GetTime)
        if ok and type(t) == "number" then
            return t
        end
    end
    return os.clock()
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
    if key_setting == nil then
        return TITLE_KEY_FALLBACK
    end
    return TITLE_DEFAULT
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
            pcall(function() title_block.Text = panel_title() end)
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

local function load_key_setting()
    if ConfigService == nil or SettingControl == nil or ContentPackageManager == nil then
        error("Mod Settings ConfigService unavailable", 0)
    end
    local package = nil
    for pkg in each(ContentPackageManager.EnabledPackages.All) do
        if pkg ~= nil and pkg.Name == PACKAGE_NAME then
            package = pkg
            break
        end
    end
    if package == nil then
        error("package " .. PACKAGE_NAME .. " not found", 0)
    end
    local found, setting = ConfigService.TryGetConfig(SettingControl, package, SETTING_NAME)
    if not found or setting == nil then
        error("setting " .. SETTING_NAME .. " not found", 0)
    end
    -- Poll once at load time to verify the setting is usable (Hold Fire pattern).
    setting:IsHit()
    return setting
end

local function close_panel()
    local frame = panel_frame
    panel_frame = nil
    title_block = nil
    list_box = nil
    result_block = nil
    events_block = nil
    active_dropdowns = {}
    last_refresh_time = nil
    prev_input_blocked = false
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
end

-- Q2: keep the first line of the last panel error so it shows in the footer result on the next open.
local function handle_gui_failure(context, err)
    local first = log_panel_error(context, err)
    last_result = "panel error (" .. context .. "): " .. first
    close_panel()
end

local function is_any_dropdown_open()
    for i = 1, #active_dropdowns do
        local dd = active_dropdowns[i]
        local ok, dropped = pcall(function() return dd.Dropped == true end)
        if ok and dropped == true then
            return true
        end
    end
    return false
end

local refresh_panel

-- Q3: an API throw on a click logs one line, shows "<action> error: <first line>" in the footer,
-- keeps the panel open, and refreshes. Only build/refresh failures close the panel.
local function run_action(context, fn)
    local ok_call, action_ok, message = pcall(fn)
    if not ok_call then
        local first = log_panel_error(context, action_ok)
        last_result = context .. " error: " .. first
    elseif message ~= nil then
        last_result = tostring(message)
    elseif action_ok == false then
        last_result = context .. " failed"
    end
    local ok_ref, ref_err = pcall(refresh_panel, true)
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

    if row.show_buttons then
        local btn_h = row.show_send and 0.26 or 0.40
        local btn_row = GUI.LayoutGroup(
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
                local turret_index = row.index
                local btn = GUI.Button(
                    GUI.RectTransform(Vector2(each_w, 1.0), btn_row.RectTransform),
                    spec.label,
                    GUI.Alignment.Center,
                    "GUIButtonSmall"
                )
                btn.Selected = spec.is_chosen == true
                pcall(function() btn.TextBlock.OverflowClip = true end)
                btn.OnClicked = function()
                    run_action("set", function()
                        return api.set(turret_index, ammo_id)
                    end)
                    return true
                end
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

        local clear_index = row.index
        local clear_btn = GUI.Button(
            GUI.RectTransform(Vector2(clear_w, 1.0), btn_row.RectTransform),
            "Clear",
            GUI.Alignment.Center,
            "GUIButtonSmall"
        )
        clear_btn.Enabled = row.clear_enabled == true
        clear_btn.OnClicked = function()
            run_action("clear", function()
                return api.clear(clear_index)
            end)
            return true
        end
    end

    if row.show_send then
        local send_row = GUI.LayoutGroup(
            GUI.RectTransform(Vector2(1.0, 0.26), row_layout.RectTransform),
            true,
            GUI.Anchor.CenterLeft
        )
        send_row.Stretch = true
        send_row.RelativeSpacing = 0.02

        local turret_key = row.turret_id ~= nil and row.turret_id or row.index
        local sel_idx, sel_bot = panel_model.pick_selected_bot(row.send_bots, selected_bots[turret_key])
        if sel_bot ~= nil then
            selected_bots[turret_key] = sel_bot.id
        else
            selected_bots[turret_key] = nil
        end

        local elem_count = math.min(6, math.max(2, #row.send_bots))
        local dd = GUI.DropDown(
            GUI.RectTransform(Vector2(0.76, 1.0), send_row.RectTransform),
            sel_bot ~= nil and sel_bot.label or "No bots",
            elem_count
        )
        for _, bot in ipairs(row.send_bots) do
            dd.AddItem(bot.label, bot.id)
        end
        if sel_idx ~= nil then
            dd.Select(sel_idx - 1)
        end
        dd.ButtonEnabled = row.send_enabled == true
        dd.OnSelected = function(_, obj)
            local id = tonumber(obj)
            if id ~= nil then
                selected_bots[turret_key] = id
            end
            return true
        end
        active_dropdowns[#active_dropdowns + 1] = dd

        local send_index = row.index
        local send_btn = GUI.Button(
            GUI.RectTransform(Vector2(0.22, 1.0), send_row.RectTransform),
            "Send",
            GUI.Alignment.Center,
            "GUIButtonSmall"
        )
        send_btn.Enabled = row.send_enabled == true
        send_btn.OnClicked = function()
            local chosen_id = selected_bots[turret_key]
            if chosen_id == nil then
                chosen_id = tonumber(dd.SelectedData)
            end
            if chosen_id == nil and row.send_bots[1] ~= nil then
                chosen_id = row.send_bots[1].id
            end
            run_action("send", function()
                return api.send(chosen_id, send_index)
            end)
            return true
        end
    end
end

refresh_panel = function(force)
    if panel_frame == nil or list_box == nil then
        return
    end
    if not force and is_any_dropdown_open() then
        return
    end
    -- Q6: read status (which may settle swaps) before list_data so rows and footer agree in one refresh.
    local ok_status, status_res = api.status_data()
    local ok_list, list_res = api.list_data()
    local events = (ok_status and type(status_res) == "table") and status_res.events or {}
    local swap_disabled = (ok_status and type(status_res) == "table") and status_res.disabled == true
    local prev_scroll = 0
    local ok_sc, sc = pcall(function() return list_box.BarScroll end)
    if ok_sc and type(sc) == "number" then
        prev_scroll = sc
    end

    active_dropdowns = {}
    list_box.Content.ClearChildren()

    if not ok_list or type(list_res) ~= "table" then
        local msg_tb = GUI.TextBlock(
            GUI.RectTransform(Vector2(1.0, 0.16), list_box.Content.RectTransform),
            tostring(list_res or "No submarine loaded."),
            nil,
            GUI.Style.Font,
            GUI.Alignment.Center,
            true
        )
        msg_tb.CanBeFocused = false
    else
        local rows = panel_model.build_rows(list_res)
        if #rows == 0 then
            local empty_tb = GUI.TextBlock(
                GUI.RectTransform(Vector2(1.0, 0.16), list_box.Content.RectTransform),
                "No turrets found on main submarine.",
                nil,
                GUI.Style.Font,
                GUI.Alignment.Center,
                true
            )
            empty_tb.CanBeFocused = false
        else
            for _, row in ipairs(rows) do
                build_row_widgets(list_box.Content.RectTransform, row)
            end
        end
    end

    pcall(function()
        list_box.RecalculateChildren()
        list_box.UpdateScrollBarSize()
        list_box.BarScroll = prev_scroll
    end)

    if title_block ~= nil then
        title_block.Text = panel_title()
    end
    local footer = panel_model.build_footer(last_result, events, panel_model.MAX_FOOTER_EVENTS, swap_disabled)
    if result_block ~= nil then
        result_block.Text = footer.result_text
    end
    if events_block ~= nil then
        events_block.Text = footer.events_text
    end
    last_refresh_time = get_wall_time()
end

local function open_panel()
    close_panel()
    if GUI == nil or GUI.Screen == nil or GUI.Screen.Selected == nil
        or GUI.Screen.Selected.Frame == nil then
        return false
    end
    local ok, err = pcall(function()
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

        title_block = GUI.TextBlock(
            GUI.RectTransform(Vector2(0.84, 1.0), header.RectTransform),
            panel_title(),
            nil,
            GUI.Style.SubHeadingFont or GUI.Style.Font,
            GUI.Alignment.CenterLeft,
            false
        )
        title_block.CanBeFocused = false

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

        events_block = GUI.TextBlock(
            GUI.RectTransform(Vector2(1.0, 0.74), footer_group.RectTransform),
            "No recent events.",
            nil,
            GUI.Style.SmallFont or GUI.Style.Font,
            GUI.Alignment.TopLeft,
            true
        )
        events_block.CanBeFocused = false

        pcall(function() root.Recalculate() end)
        refresh_panel(true)
    end)
    if not ok then
        handle_gui_failure("open_panel", err)
        return false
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
            -- Closed: zero work beyond reading the toggle key (U1, U5).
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

        local now_t = get_wall_time()
        if last_refresh_time == nil or (now_t - last_refresh_time) >= REFRESH_INTERVAL then
            refresh_panel(false)
        end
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
end

local function on_stop()
    close_panel()
    last_result = ""
    selected_bots = {}
    error_times = {}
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

local ok_setting, loaded_key = pcall(load_key_setting)
if ok_setting then
    key_setting = loaded_key
else
    log_line("panel key setting unavailable (" .. tostring(loaded_key) .. "); falling back to F6")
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
