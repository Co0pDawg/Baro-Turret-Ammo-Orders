-- Turret Ammo Orders: in-game icon-menu picker panel (client, singleplayer only, rules M1-M10, N1-N3).
-- Thin GUI glue over the pure row model (Lua/TurretAmmoOrders/panel_model.lua) and the shared
-- TurretAmmoOrders API (Lua/Autorun/turretammo.lua). Implements in-place updates (F1/M10), spread
-- row building (N1), per-row rebuilds inside existing row frames (N2), per-row dropdown deferral (N3),
-- top-down Recalculate on build/rebuild (F2), budgeted resumable refreshes (F3-F4), instant clicks (F5),
-- fast reopen (closing stops its own pass; while closed the core only steps scans requested by
-- a waiting gunner, the round-start scan, or Load Items helpers, F6/H7), and close-time evidence logging (F7).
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
-- O2: header button texts: what a click on an ammo icon changes.
local MODE_ONE_TEXT = "Change: this turret"
local MODE_TYPE_TEXT = "Change: all of this type"
local MODE_TOOLTIP = "Choose whether an ammo icon changes only its own turret or every turret of the same type. "
    .. "For a whole type, the icon clears only when all of them already have that ammo."
local PAUSE_SETTING_NAME = "PauseOnOpen"
local TITLE_DEFAULT = "Turret Ammo Orders"
local TITLE_KEY_NOTE = "using F6"
local TITLE_PAUSE_UNAVAILABLE_NOTE = "no pause"
local TITLE_PAUSE_FAILED_NOTE = "pause failed"
local READING_TEXT = "Reading turrets..."
local THINK_HOOK_ID = "turretammo.panel.think"
local ROUND_END_HOOK_ID = "turretammo.panel.roundend"
local STOP_HOOK_ID = "turretammo.panel.stop"
local GAMESCREEN_PATCH_ID = "turretammo.panel.gamescreen"
local ESCAPE_PATCH_ID = "turretammo.panel.escape"

-- M3: fixed uniform row height so status changes never shift other rows.
local ROW_HEIGHT_REL = 0.165
local LOADED_BAR_MAX_W = 0.92
local LOADED_BAR_H = 0.07
local TILE_BORDER_THICKNESS = 0.04

-- Theme colours matching the mockup (Main.dc.html) and M8 status colours.
local function make_color(r, g, b, a)
    if Color ~= nil then
        return Color(r, g, b, a or 255)
    end
    return { R = r, G = g, B = b, A = a or 255 }
end

local COLOR_PANEL_BG = make_color(16, 25, 26, 255)            -- #10191a
local COLOR_PANEL_BORDER = make_color(63, 90, 85, 255)        -- #3f5a55
local COLOR_ROW_BG = make_color(24, 36, 36, 255)              -- #182424
local COLOR_ROW_BORDER = make_color(38, 56, 55, 255)          -- #263837
local COLOR_CLOSE_BG = make_color(29, 43, 43, 255)            -- #1d2b2b
local COLOR_CLOSE_HOVER = make_color(42, 62, 62, 255)
local COLOR_CLOSE_PRESSED = make_color(52, 76, 76, 255)
local COLOR_TEXT_MAIN = make_color(220, 230, 226, 255)        -- #dce6e2
local COLOR_TEXT_MUTED = make_color(169, 187, 181, 255)       -- #a9bbb5
local COLOR_TILE_BG = make_color(16, 25, 26, 255)             -- #10191a
local COLOR_TILE_HOVER = make_color(26, 41, 42, 255)
local COLOR_TILE_PRESSED = make_color(35, 54, 55, 255)
local COLOR_TILE_CHOSEN_BG = make_color(58, 47, 28, 255)      -- #3a2f1c
local COLOR_TILE_CHOSEN_HOVER = make_color(74, 60, 36, 255)
local COLOR_TILE_CHOSEN_PRESSED = make_color(87, 71, 43, 255)
local COLOR_TILE_BORDER = make_color(54, 80, 76, 255)         -- #36504c
local COLOR_CHOSEN_BORDER = make_color(240, 166, 60, 255)     -- #f0a63c
local COLOR_LOADED_BAR = make_color(108, 192, 143, 255)       -- #6cc08f
local COLOR_COUNT = make_color(255, 255, 255, 255)            -- #ffffff
local COLOR_COUNT_DIM = make_color(160, 170, 166, 180)
local COLOR_SEND_BG = make_color(47, 93, 80, 255)             -- #2f5d50
local COLOR_SEND_HOVER = make_color(60, 115, 100, 255)
local COLOR_SEND_PRESSED = make_color(39, 76, 66, 255)
local COLOR_SEND_DISABLED = make_color(29, 43, 43, 255)       -- #1d2b2b
local COLOR_SEND_BORDER = make_color(106, 160, 143, 255)      -- #6aa08f
local COLOR_SEND_TEXT = make_color(255, 255, 255, 255)

local STATUS_COLORS = {
    grey = COLOR_TEXT_MUTED,                                  -- #a9bbb5
    orange = make_color(246, 189, 106, 255),                  -- #f6bd6a
    green = make_color(143, 214, 173, 255),                   -- #8fd6ad
    red = make_color(255, 157, 134, 255),                     -- #ff9d86
}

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
local footer_block = nil
local shown_footer_text = nil
local list_mode = "none" -- "none" | "reading" | "error" | "empty" | "rows"
local placeholder_tb = nil
local shown_placeholder_text = nil
local target_rows = {}
local target_count = 0
local rendered_rows = {}
local rendered_models = {}
local rendered_count = 0
local dirty_rebuild = {}
local dirty_update = {}
local rebuild_prev_scroll = nil
local active_dropdowns = {}
local pending_apply = nil
-- F3 & N1-N2: a finished pass waits here and is drawn in later thinks, never in the think that scanned.
local queued_data = nil
local ROWS_PER_BUILD = 2
-- Real widgets cost more than the benchmark's stubs: no further row is started in a think after this many seconds.
local ROW_BUILD_BUDGET = 0.006
local ROWS_PER_THINK = 4
local selected_bots = {}
local last_result = ""
local last_result_seq = -1
local last_event_seq = nil
local last_status_events = {}
local last_swap_disabled = false
-- M5: icon resolution cached per identifier for the round (cleared on roundEnd and stop).
local icon_cache = {}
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

-- Sets all five GUIComponent colour states so parent State propagation (GUIButton.Update -> child.State,
-- GUIImage.Draw -> State = Parent.State) never shifts or hides a child frame or dimmed icon.
local function set_all_state_colors(comp, col)
    comp.Color = col
    comp.HoverColor = col
    comp.SelectedColor = col
    comp.PressedColor = col
    comp.DisabledColor = col
end

-- Draws a 4-edge border as thin child GUIFrames (CanBeFocused = false) so it renders on top of a GUIButton's
-- own child Frame (GUIButton.Draw draws OutlineColor before children, so the child Frame covers it).
local function build_border_frames(parent_rt, col, thickness_x, thickness_y)
    local tx = thickness_x
    local ty = thickness_y or thickness_x
    local top = GUI.Frame(GUI.RectTransform(Vector2(1.0, ty), parent_rt, GUI.Anchor.TopLeft), nil, col)
    local bottom = GUI.Frame(GUI.RectTransform(Vector2(1.0, ty), parent_rt, GUI.Anchor.BottomLeft), nil, col)
    local left = GUI.Frame(GUI.RectTransform(Vector2(tx, 1.0), parent_rt, GUI.Anchor.TopLeft), nil, col)
    local right = GUI.Frame(GUI.RectTransform(Vector2(tx, 1.0), parent_rt, GUI.Anchor.TopRight), nil, col)
    local frames = { top, bottom, left, right }
    for i = 1, 4 do
        frames[i].CanBeFocused = false
        set_all_state_colors(frames[i], col)
    end
    return frames
end

local function set_border_color(borders, col)
    for i = 1, 4 do
        set_all_state_colors(borders[i], col)
    end
end

-- M5: resolve an ammo type's sprite and tint once per identifier per round (matching Inventory.cs:
-- prefab.InventoryIcon + InventoryIconColor, else prefab.Sprite + SpriteColor).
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

local function read_color_rgba(raw_col)
    if raw_col == nil then
        return 255, 255, 255, 255
    end
    local ok, r, g, b, a = pcall(function()
        return raw_col.R, raw_col.G, raw_col.B, raw_col.A
    end)
    if ok and type(r) == "number" and type(g) == "number" and type(b) == "number" then
        return r, g, b, type(a) == "number" and a or 255
    end
    return 255, 255, 255, 255
end

local function resolve_icon(identifier)
    local cached = icon_cache[identifier]
    if cached ~= nil then
        return cached
    end
    local ok, sprite, raw_col = pcall(function()
        local prefab = find_item_prefab(identifier)
        if prefab == nil then
            error("prefab not found", 0)
        end
        local inv = prefab.InventoryIcon
        if inv ~= nil then
            return inv, prefab.InventoryIconColor
        end
        local spr = prefab.Sprite
        if spr ~= nil then
            return spr, prefab.SpriteColor
        end
        return nil, nil
    end)
    if not ok or sprite == nil then
        local reason = ok and "no sprite" or first_error_line(sprite)
        log_line("icon fallback for " .. tostring(identifier) .. ": " .. reason)
        local entry = { ok = false }
        icon_cache[identifier] = entry
        return entry
    end
    local r, g, b, a = read_color_rgba(raw_col)
    local entry = {
        ok = true,
        sprite = sprite,
        full_color = make_color(r, g, b, a),
        dim_color = make_color(
            math.floor(r * 0.5),
            math.floor(g * 0.5),
            math.floor(b * 0.5),
            math.floor(a * 0.7)
        ),
    }
    icon_cache[identifier] = entry
    return entry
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

-- A panel error stays in the footer until the player's next action: no swap event counts as newer than it.
local function set_panel_error_result(text)
    last_result = text
    last_result_seq = math.huge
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
        set_panel_error_result("panel error (PanelKey.IsHit): " .. first)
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
    target_rows = {}
    target_count = 0
    rendered_rows = {}
    rendered_models = {}
    rendered_count = 0
    dirty_rebuild = {}
    dirty_update = {}
    rebuild_prev_scroll = nil
    active_dropdowns = {}
    pending_apply = nil
    queued_data = nil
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
    footer_block = nil
    shown_footer_text = nil
    prev_input_blocked = false
    pause_failed = false
    unpause_game()
    reset_list_widget_state()

    if frame ~= nil then
        -- Taken off the screen first and on its own, so a failing clean-up cannot leave the panel showing.
        local ok_detach, detach_err = pcall(function()
            if frame.Parent ~= nil then
                frame.Parent.RemoveChild(frame)
            end
        end)
        if not ok_detach then
            log_panel_error("close", detach_err)
        end
        pcall(function()
            if frame.ClearChildren ~= nil then
                frame.ClearChildren()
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

-- O3: a close during play, as opposed to a round end or Lua stop, also calls out the new orders.
local function close_panel_and_announce()
    close_panel()
    api.announce_orders()
end

-- Q2: keep the first line of the last panel error so it shows in the footer on the next open.
local function handle_gui_failure(context, err)
    local first = log_panel_error(context, err)
    set_panel_error_result("panel error (" .. context .. "): " .. first)
    close_panel_and_announce()
end

local function is_row_dropdown_open(row_idx)
    local dd = active_dropdowns[row_idx]
    if dd == nil then
        return false
    end
    local ok, dropped = pcall(function() return dd.Dropped == true end)
    return ok and dropped == true
end

local function is_any_dropdown_open()
    for _, dd in pairs(active_dropdowns) do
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
        last_result, last_status_events, last_swap_disabled, last_result_seq, last_event_seq
    )
    if footer_block ~= nil and shown_footer_text ~= footer.text then
        footer_block.Text = footer.text
        shown_footer_text = footer.text
    end
end

local function read_status()
    local ok_status, status_res = api.status_data()
    if ok_status and type(status_res) == "table" then
        last_status_events = status_res.events or {}
        last_swap_disabled = status_res.disabled == true
        last_event_seq = type(status_res.event_seq) == "number" and status_res.event_seq or nil
    else
        last_status_events = {}
        last_swap_disabled = false
        last_event_seq = nil
    end
    return ok_status, status_res
end

local refresh_after_click

-- O2: true while a click on an ammo icon changes every turret of that type; kept until the game or Lua restarts.
local is_type_mode = false

-- Q3 & F5: an API throw on a click logs one line, shows "<action> error: <first line>" in the footer,
-- keeps the panel open, and refreshes that row in the same tick with no item scan.
local function run_action(context, turret_id, fn)
    local ok_call, action_ok, message, changed_ids = pcall(fn)
    if not ok_call then
        local first = log_panel_error(context, action_ok)
        last_result = context .. " error: " .. first
    elseif message ~= nil then
        last_result = tostring(message)
    elseif action_ok == false then
        last_result = context .. " failed"
    end
    local ok_ref, ref_err = pcall(refresh_after_click, turret_id, ok_call and changed_ids or nil)
    if not ok_ref then
        handle_gui_failure("refresh after " .. context, ref_err)
    end
end

local function apply_tile_choice_style(btn, borders, is_chosen)
    if is_chosen then
        btn.Color = COLOR_TILE_CHOSEN_BG
        btn.HoverColor = COLOR_TILE_CHOSEN_HOVER
        btn.SelectedColor = COLOR_TILE_CHOSEN_BG
        btn.PressedColor = COLOR_TILE_CHOSEN_PRESSED
        set_border_color(borders, COLOR_CHOSEN_BORDER)
    else
        btn.Color = COLOR_TILE_BG
        btn.HoverColor = COLOR_TILE_HOVER
        btn.SelectedColor = COLOR_TILE_BG
        btn.PressedColor = COLOR_TILE_PRESSED
        set_border_color(borders, COLOR_TILE_BORDER)
    end
end

local function apply_tile_dimming(w, is_dimmed)
    if w.img ~= nil then
        set_all_state_colors(w.img, is_dimmed and w.icon.dim_color or w.icon.full_color)
    else
        local col = is_dimmed and COLOR_COUNT_DIM or COLOR_TEXT_MAIN
        w.btn.TextBlock.OverrideTextColor(col)
        w.btn.TextBlock.PressedTextColor = col
    end
    w.count_tb.OverrideTextColor(is_dimmed and COLOR_COUNT_DIM or COLOR_COUNT)
end

local function apply_loaded_bar(bar_frame, is_loaded, loaded_pct)
    local show = is_loaded and loaded_pct > 0
    bar_frame.Visible = show
    if show then
        bar_frame.RectTransform.RelativeSize = Vector2(LOADED_BAR_MAX_W * (loaded_pct / 100), LOADED_BAR_H)
    end
end

local function build_tile_widget(parent_rt, spec, tile_layout, row_index, row_turret_id)
    local ammo_id = spec.identifier
    local is_chosen = spec.is_chosen == true
    local is_dimmed = spec.is_dimmed == true
    local icon = resolve_icon(ammo_id)

    local tile_rt = GUI.RectTransform(Vector2(tile_layout.width, tile_layout.height), parent_rt, GUI.Anchor.CenterLeft)
    local btn = GUI.Button(
        tile_rt,
        icon.ok and "" or spec.name,
        GUI.Alignment.Center,
        nil
    )
    btn.Selected = is_chosen
    btn.ToolTip = spec.tooltip

    local img = nil
    if icon.ok then
        local ok_img, img_or_err = pcall(function()
            local img_rt = GUI.RectTransform(Vector2(0.80, 0.68), btn.RectTransform, GUI.Anchor.TopCenter)
            img_rt.RelativeOffset = Vector2(0.0, 0.06)
            local built = GUI.Image(img_rt, icon.sprite, true)
            built.CanBeFocused = false
            -- GUIImage skips at least one frame when it loads asynchronously, even for a texture already in memory.
            built.LoadAsynchronously = icon.sprite.Loaded ~= true
            set_all_state_colors(built, is_dimmed and icon.dim_color or icon.full_color)
            return built
        end)
        if ok_img and img_or_err ~= nil then
            img = img_or_err
        else
            log_line("icon fallback for " .. tostring(ammo_id) .. ": " .. first_error_line(img_or_err))
            icon = { ok = false }
            icon_cache[ammo_id] = icon
            btn.Text = spec.name
        end
    end

    if img == nil then
        local text_col = is_dimmed and COLOR_COUNT_DIM or COLOR_TEXT_MAIN
        btn.Font = GUI.Style.SmallFont or GUI.Style.Font
        btn.TextBlock.Wrap = true
        btn.TextBlock.OverflowClip = true
        btn.TextBlock.OverrideTextColor(text_col)
        btn.TextBlock.PressedTextColor = text_col
    end

    local count_rt = GUI.RectTransform(Vector2(0.90, 0.30), btn.RectTransform, GUI.Anchor.BottomRight)
    count_rt.RelativeOffset = Vector2(0.05, 0.12)
    local count_tb = GUI.TextBlock(
        count_rt,
        spec.count_text,
        is_dimmed and COLOR_COUNT_DIM or COLOR_COUNT,
        GUI.Style.SmallFont or GUI.Style.Font,
        GUI.Alignment.BottomRight,
        false,
        nil
    )
    count_tb.Shadow = true
    count_tb.CanBeFocused = false

    -- M7: green loaded bar along the bottom edge, width = condition percent.
    local initial_bar_w = (spec.is_loaded and spec.loaded_pct > 0)
        and (LOADED_BAR_MAX_W * (spec.loaded_pct / 100)) or 0.0
    local bar_rt = GUI.RectTransform(Vector2(initial_bar_w, LOADED_BAR_H), btn.RectTransform, GUI.Anchor.BottomLeft)
    bar_rt.RelativeOffset = Vector2(0.04, 0.03)
    local bar_frame = GUI.Frame(bar_rt, nil, COLOR_LOADED_BAR)
    bar_frame.CanBeFocused = false
    set_all_state_colors(bar_frame, COLOR_LOADED_BAR)
    bar_frame.Visible = spec.is_loaded and spec.loaded_pct > 0

    -- M6: border drawn LAST as thin child frames (CanBeFocused = false) so GUIButton's child Frame never covers it.
    local borders = build_border_frames(btn.RectTransform, is_chosen and COLOR_CHOSEN_BORDER or COLOR_TILE_BORDER,
        TILE_BORDER_THICKNESS)
    apply_tile_choice_style(btn, borders, is_chosen)

    local widget = {
        btn = btn,
        img = img,
        icon = icon,
        count_tb = count_tb,
        bar_frame = bar_frame,
        borders = borders,
        count_text = spec.count_text,
        is_chosen = is_chosen,
        is_dimmed = is_dimmed,
        is_loaded = spec.is_loaded == true,
        loaded_pct = spec.loaded_pct,
        tooltip = spec.tooltip,
    }

    -- M6: clicking the chosen tile clears the choice; clicking another sets it.
    -- Reads widget.is_chosen dynamically so in-place toggles stay accurate without a rebuild.
    btn.OnClicked = function()
        local opts = row_turret_id ~= nil and { turret_id = row_turret_id } or nil
        if is_type_mode and row_turret_id ~= nil then
            run_action("set type", row_turret_id, function()
                return api.toggle_type(row_turret_id, ammo_id)
            end)
        elseif widget.is_chosen then
            run_action("clear", row_turret_id, function()
                return api.clear(row_index, opts)
            end)
        else
            run_action("set", row_turret_id, function()
                return api.set(row_index, ammo_id, opts)
            end)
        end
        return true
    end

    return widget
end

-- Populates an already-created (empty) row_frame with borders and its three-column layout.
-- Shared by initial row builds (N1) and one-row rebuilds inside an existing row_frame (N2).
local function populate_row_frame(row_frame, row)
    build_border_frames(row_frame.RectTransform, COLOR_ROW_BORDER, 0.002, 0.015)

    local row_layout = GUI.LayoutGroup(
        GUI.RectTransform(Vector2(0.97, 0.86), row_frame.RectTransform, GUI.Anchor.Center),
        true,
        GUI.Anchor.CenterLeft
    )
    row_layout.Stretch = true
    row_layout.RelativeSpacing = 0.015

    -- Left column: display name (with console index tooltip) over crew line, plus mode toggle for refill rows.
    local left_col = GUI.LayoutGroup(
        GUI.RectTransform(Vector2(0.22, 1.0), row_layout.RectTransform),
        false
    )
    left_col.Stretch = true
    left_col.RelativeSpacing = row.show_mode_btn and 0.03 or 0.04

    local name_tb = GUI.TextBlock(
        GUI.RectTransform(Vector2(1.0, row.show_mode_btn and 0.36 or 0.54), left_col.RectTransform),
        row.display_name,
        COLOR_TEXT_MAIN,
        GUI.Style.Font,
        GUI.Alignment.BottomLeft,
        false
    )
    name_tb.CanBeFocused = true
    name_tb.OverflowClip = true
    name_tb.ToolTip = row.name_tooltip

    local crew_tb = GUI.TextBlock(
        GUI.RectTransform(Vector2(1.0, row.show_mode_btn and 0.28 or 0.42), left_col.RectTransform),
        row.crew_text,
        COLOR_TEXT_MUTED,
        GUI.Style.SmallFont or GUI.Style.Font,
        row.show_mode_btn and GUI.Alignment.CenterLeft or GUI.Alignment.TopLeft,
        false
    )
    crew_tb.CanBeFocused = false
    crew_tb.OverflowClip = true

    local row_turret_id = row.turret_id
    local row_index = row.index
    local mode_btn = nil
    local mode_state = nil
    if row.show_mode_btn then
        mode_state = { load_mode = row.load_mode }
        mode_btn = GUI.Button(
            GUI.RectTransform(Vector2(0.88, 0.30), left_col.RectTransform),
            row.mode_btn_text,
            GUI.Alignment.Center,
            nil,
            COLOR_CLOSE_BG
        )
        mode_btn.Font = GUI.Style.SmallFont or GUI.Style.Font
        mode_btn.ToolTip = row.mode_btn_tooltip
        mode_btn.Color = COLOR_CLOSE_BG
        mode_btn.HoverColor = COLOR_CLOSE_HOVER
        mode_btn.SelectedColor = COLOR_CLOSE_BG
        mode_btn.PressedColor = COLOR_CLOSE_PRESSED
        mode_btn.TextColor = COLOR_TEXT_MAIN
        mode_btn.HoverTextColor = COLOR_TEXT_MAIN
        mode_btn.SelectedTextColor = COLOR_TEXT_MAIN
        mode_btn.TextBlock.PressedTextColor = COLOR_TEXT_MAIN
        mode_btn.TextBlock.OverflowClip = true
        build_border_frames(mode_btn.RectTransform, COLOR_PANEL_BORDER, 0.015, 0.06)
        mode_btn.OnClicked = function()
            local next_mode = mode_state.load_mode == logic.LOAD_MODE_ONE
                and logic.LOAD_MODE_FILL or logic.LOAD_MODE_ONE
            local opts = row_turret_id ~= nil
                and { turret_id = row_turret_id, all_of_type = is_type_mode } or nil
            run_action("mode", row_turret_id, function()
                return api.set_load_mode(row_index, next_mode, opts)
            end)
            return true
        end
    end

    -- Middle column: icon tiles (or "No ammo aboard", or empty for a multi-slot loader the mod leaves alone).
    local tile_row = nil
    local ammo_widgets = {}
    local ammo_widget_count = 0

    if row.show_tiles then
        tile_row = GUI.LayoutGroup(
            GUI.RectTransform(Vector2(0.49, 1.0), row_layout.RectTransform),
            true,
            GUI.Anchor.CenterLeft
        )
        tile_row.Stretch = false
        tile_row.RelativeSpacing = row.tile_layout.gap

        if #row.tiles > 0 then
            for _, spec in ipairs(row.tiles) do
                ammo_widget_count = ammo_widget_count + 1
                ammo_widgets[ammo_widget_count] = build_tile_widget(
                    tile_row.RectTransform, spec, row.tile_layout, row_index, row_turret_id
                )
            end
        else
            local none_tb = GUI.TextBlock(
                GUI.RectTransform(Vector2(1.0, 1.0), tile_row.RectTransform),
                "No ammo aboard",
                COLOR_TEXT_MUTED,
                GUI.Style.SmallFont or GUI.Style.Font,
                GUI.Alignment.CenterLeft,
                false
            )
            none_tb.CanBeFocused = false
            none_tb.OverflowClip = true
        end
    else
        -- Row for a multi-slot loader the mod leaves alone (not a railgun loader): blank spacer, no icons (M1).
        local spacer = GUI.Frame(
            GUI.RectTransform(Vector2(0.49, 1.0), row_layout.RectTransform),
            nil,
            COLOR_ROW_BG
        )
        spacer.CanBeFocused = false
        set_all_state_colors(spacer, COLOR_ROW_BG)
    end

    -- Right column (M3 & M8): status line over bot picker + Send when offered.
    local right_col = GUI.LayoutGroup(
        GUI.RectTransform(Vector2(0.26, 1.0), row_layout.RectTransform),
        false
    )
    right_col.Stretch = true
    right_col.RelativeSpacing = 0.06

    local status_col_val = STATUS_COLORS[row.status_color] or COLOR_TEXT_MUTED
    local status_h = row.show_send and 0.44 or 1.0
    local status_tb = GUI.TextBlock(
        GUI.RectTransform(Vector2(1.0, status_h), right_col.RectTransform),
        row.status_text,
        status_col_val,
        GUI.Style.SmallFont or GUI.Style.Font,
        GUI.Alignment.CenterLeft,
        true
    )
    status_tb.CanBeFocused = false
    status_tb.OverflowClip = true

    local send_row = nil
    local send_dd = nil
    local dd_enabled = false
    local send_btn = nil
    local send_enabled = false
    local send_borders = nil
    local turret_key = row_turret_id ~= nil and row_turret_id or row_index

    if row.show_send then
        send_row = GUI.LayoutGroup(
            GUI.RectTransform(Vector2(1.0, 0.50), right_col.RectTransform),
            true,
            GUI.Anchor.CenterLeft
        )
        send_row.Stretch = true
        send_row.RelativeSpacing = 0.03

        local sel_idx, sel_bot = panel_model.pick_selected_bot(row.send_bots, selected_bots[turret_key])
        if sel_bot ~= nil then
            selected_bots[turret_key] = sel_bot.id
        else
            selected_bots[turret_key] = nil
        end

        local elem_count = math.min(6, math.max(2, #row.send_bots))
        send_dd = GUI.DropDown(
            GUI.RectTransform(Vector2(0.68, 1.0), send_row.RectTransform),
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

        send_enabled = row.send_enabled == true
        send_btn = GUI.Button(
            GUI.RectTransform(Vector2(0.29, 1.0), send_row.RectTransform),
            "Send",
            GUI.Alignment.Center,
            nil,
            COLOR_SEND_BG
        )
        send_btn.Color = COLOR_SEND_BG
        send_btn.HoverColor = COLOR_SEND_HOVER
        send_btn.SelectedColor = COLOR_SEND_BG
        send_btn.PressedColor = COLOR_SEND_PRESSED
        send_btn.Frame.DisabledColor = COLOR_SEND_DISABLED
        send_btn.TextColor = COLOR_SEND_TEXT
        send_btn.HoverTextColor = COLOR_SEND_TEXT
        send_btn.SelectedTextColor = COLOR_SEND_TEXT
        send_btn.TextBlock.PressedTextColor = COLOR_SEND_TEXT
        send_btn.TextBlock.DisabledTextColor = COLOR_TEXT_MUTED
        send_borders = build_border_frames(
            send_btn.RectTransform, send_enabled and COLOR_SEND_BORDER or COLOR_TILE_BORDER, 0.02, 0.04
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
        left_col = left_col,
        tile_row = tile_row,
        right_col = right_col,
        send_row = send_row,
        name_tb = name_tb,
        display_name = row.display_name,
        name_tooltip = row.name_tooltip,
        crew_tb = crew_tb,
        crew_text = row.crew_text,
        mode_btn = mode_btn,
        mode_state = mode_state,
        mode_btn_text = row.mode_btn_text,
        mode_btn_tooltip = row.mode_btn_tooltip,
        status_tb = status_tb,
        status_text = row.status_text,
        status_color = row.status_color,
        ammo_widgets = ammo_widgets,
        ammo_widget_count = ammo_widget_count,
        send_dd = send_dd,
        dd_enabled = dd_enabled,
        send_btn = send_btn,
        send_enabled = send_enabled,
        send_borders = send_borders,
        turret_key = turret_key,
    }
end

-- F1 & M10: update an existing row's widgets in place, writing each property only when its value changed.
local function update_row_in_place(entry, row)
    if entry.display_name ~= row.display_name then
        entry.name_tb.Text = row.display_name
        entry.display_name = row.display_name
    end
    if entry.name_tooltip ~= row.name_tooltip then
        entry.name_tb.ToolTip = row.name_tooltip
        entry.name_tooltip = row.name_tooltip
    end
    if entry.crew_text ~= row.crew_text then
        entry.crew_tb.Text = row.crew_text
        entry.crew_text = row.crew_text
    end
    if entry.mode_btn ~= nil then
        entry.mode_state.load_mode = row.load_mode
        if entry.mode_btn_text ~= row.mode_btn_text then
            entry.mode_btn.Text = row.mode_btn_text
            entry.mode_btn_text = row.mode_btn_text
        end
        if entry.mode_btn_tooltip ~= row.mode_btn_tooltip then
            entry.mode_btn.ToolTip = row.mode_btn_tooltip
            entry.mode_btn_tooltip = row.mode_btn_tooltip
        end
    end
    if entry.status_text ~= row.status_text then
        entry.status_tb.Text = row.status_text
        entry.status_text = row.status_text
    end
    if entry.status_color ~= row.status_color then
        entry.status_tb.OverrideTextColor(STATUS_COLORS[row.status_color] or COLOR_TEXT_MUTED)
        entry.status_color = row.status_color
    end
    if row.show_tiles then
        for i = 1, entry.ammo_widget_count do
            local spec = row.tiles[i]
            local w = entry.ammo_widgets[i]
            if w.count_text ~= spec.count_text then
                w.count_tb.Text = spec.count_text
                w.count_text = spec.count_text
            end
            local chosen = spec.is_chosen == true
            if w.is_chosen ~= chosen then
                w.is_chosen = chosen
                w.btn.Selected = chosen
                apply_tile_choice_style(w.btn, w.borders, chosen)
            end
            if w.tooltip ~= spec.tooltip then
                w.btn.ToolTip = spec.tooltip
                w.tooltip = spec.tooltip
            end
            local dimmed = spec.is_dimmed == true
            if w.is_dimmed ~= dimmed then
                w.is_dimmed = dimmed
                apply_tile_dimming(w, dimmed)
            end
            local loaded = spec.is_loaded == true
            if w.is_loaded ~= loaded or w.loaded_pct ~= spec.loaded_pct then
                w.is_loaded = loaded
                w.loaded_pct = spec.loaded_pct
                apply_loaded_bar(w.bar_frame, loaded, spec.loaded_pct)
            end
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
            set_border_color(entry.send_borders, send_en and COLOR_SEND_BORDER or COLOR_TILE_BORDER)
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
        COLOR_TEXT_MUTED,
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

-- F2: lay out one row's created GUILayoutGroups top-down after all children exist.
local function recalculate_row_layout(entry)
    entry.row_layout.Recalculate()
    entry.left_col.Recalculate()
    if entry.tile_row ~= nil then
        entry.tile_row.Recalculate()
    end
    entry.right_col.Recalculate()
    if entry.send_row ~= nil then
        entry.send_row.Recalculate()
    end
    -- GUITextBlock reads Wrap and OverflowClip only in SetTextPos, which setting them does not call.
    entry.name_tb.SetTextPos()
    entry.crew_tb.SetTextPos()
    if entry.mode_btn ~= nil then
        entry.mode_btn.TextBlock.SetTextPos()
    end
    for i = 1, entry.ammo_widget_count do
        local w = entry.ammo_widgets[i]
        if w.img == nil then
            w.btn.TextBlock.SetTextPos()
        end
    end
end

local function build_new_row(row_idx, row)
    local row_frame = GUI.Frame(
        GUI.RectTransform(Vector2(1.0, ROW_HEIGHT_REL), list_box.Content.RectTransform),
        nil,
        COLOR_ROW_BG
    )
    row_frame.CanBeFocused = false
    set_all_state_colors(row_frame, COLOR_ROW_BG)
    local entry = populate_row_frame(row_frame, row)
    rendered_rows[row_idx] = entry
    rendered_models[row_idx] = row
    active_dropdowns[row_idx] = entry.send_dd
    dirty_rebuild[row_idx] = nil
    dirty_update[row_idx] = nil
    return entry
end

-- N2 & N3: rebuild one row inside its existing row_frame, forgetting its old dropdown widget
-- and laying out its created layout groups top-down in the same tick.
local function rebuild_single_row(row_idx, row)
    local old_entry = rendered_rows[row_idx]
    local row_frame = old_entry.row_frame
    active_dropdowns[row_idx] = nil
    row_frame.ClearChildren()
    local entry = populate_row_frame(row_frame, row)
    rendered_rows[row_idx] = entry
    rendered_models[row_idx] = row
    active_dropdowns[row_idx] = entry.send_dd
    dirty_rebuild[row_idx] = nil
    dirty_update[row_idx] = nil
    recalculate_row_layout(entry)
    session_rebuilds = session_rebuilds + 1
    return entry
end

local function finish_new_rows(first_idx, last_idx)
    if last_idx < first_idx then
        return
    end
    pcall(function()
        list_box.UpdateScrollBarSize()
        list_box.RecalculateChildren()
    end)
    for i = first_idx, last_idx do
        recalculate_row_layout(rendered_rows[i])
    end
    if rendered_count >= target_count and rebuild_prev_scroll ~= nil then
        local prev_scroll = rebuild_prev_scroll
        rebuild_prev_scroll = nil
        pcall(function()
            list_box.BarScroll = prev_scroll
        end)
    end
end

local function is_build_budget_spent(start_t)
    return get_real_clock() - start_t >= ROW_BUILD_BUDGET
end

-- N1 & F2: clear the list and build up to ROWS_PER_BUILD rows immediately (at least 1; stops once ROW_BUILD_BUDGET
-- is spent), leaving the rest for later thinks.
local function start_full_rebuild(rows)
    -- A rebuild that interrupts another one keeps the position the first one still had to restore.
    local prev_scroll = rebuild_prev_scroll
    if prev_scroll == nil and list_mode == "rows" then
        local ok_sc, sc = pcall(function() return list_box.BarScroll end)
        if ok_sc and type(sc) == "number" and sc ~= 0 then
            prev_scroll = sc
        end
    end

    list_box.Content.ClearChildren()
    reset_list_widget_state()

    local count = #rows
    list_mode = "rows"
    target_rows = rows
    target_count = count
    rebuild_prev_scroll = prev_scroll
    session_rebuilds = session_rebuilds + 1

    local build_start = get_real_clock()
    local first_batch = 0
    while first_batch < math.min(ROWS_PER_BUILD, count)
        and (first_batch == 0 or not is_build_budget_spent(build_start)) do
        first_batch = first_batch + 1
        build_new_row(first_batch, rows[first_batch])
    end
    rendered_count = first_batch
    finish_new_rows(1, first_batch)
end

-- N1 & N2: update target_rows for an unchanged turret list (same ids and order).
-- Built rows (1..rendered_count) are classified as dirty_rebuild or dirty_update;
-- unbuilt rows (rendered_count+1..target_count) will be built from the newest target_rows.
local function reconcile_same_turret_list(rows)
    target_rows = rows
    target_count = #rows
    for i = 1, rendered_count do
        if not panel_model.is_same_row_structure(rendered_models[i], rows[i]) then
            dirty_rebuild[i] = true
            dirty_update[i] = nil
        else
            dirty_rebuild[i] = nil
            dirty_update[i] = true
        end
    end
end

local function has_ready_build_work()
    if list_mode ~= "rows" then
        return false
    end
    if rendered_count < target_count then
        return true
    end
    for i = 1, rendered_count do
        if dirty_rebuild[i] and not is_row_dropdown_open(i) then
            return true
        end
    end
    return false
end

local function has_dirty_update_work()
    if list_mode ~= "rows" then
        return false
    end
    for i = 1, rendered_count do
        if dirty_update[i] then
            return true
        end
    end
    return false
end

-- N1, N2 & N3: build or rebuild at most ROWS_PER_BUILD rows in one think, laying each out top-down (F2).
-- Skips any dirty_rebuild row whose own dropdown is open (N3) while still rebuilding other rows.
local function step_row_builds()
    local build_start = get_real_clock()
    local built = 0
    local rebuilt_any = false
    for i = 1, rendered_count do
        if dirty_rebuild[i] and not is_row_dropdown_open(i) then
            rebuild_single_row(i, target_rows[i])
            built = built + 1
            rebuilt_any = true
            if built >= ROWS_PER_BUILD or is_build_budget_spent(build_start) then
                break
            end
        end
    end

    local new_first = rendered_count + 1
    local new_last = rendered_count
    while rendered_count < target_count
        and (built == 0 or (built < ROWS_PER_BUILD and not is_build_budget_spent(build_start))) do
        local next_idx = rendered_count + 1
        build_new_row(next_idx, target_rows[next_idx])
        rendered_count = next_idx
        new_last = next_idx
        built = built + 1
    end

    if new_last >= new_first then
        finish_new_rows(new_first, new_last)
    elseif rebuilt_any then
        pcall(function()
            list_box.RecalculateChildren()
        end)
    end
    return built
end

local function step_row_updates()
    local updated = 0
    for i = 1, rendered_count do
        if dirty_update[i] then
            dirty_update[i] = nil
            update_row_in_place(rendered_rows[i], target_rows[i])
            rendered_models[i] = target_rows[i]
            updated = updated + 1
            if updated >= ROWS_PER_THINK then
                break
            end
        end
    end
    return updated
end

local function find_row_index_by_turret_id(rows, turret_id)
    if turret_id == nil then
        return nil
    end
    for i = 1, #rows do
        if rows[i].turret_id == turret_id then
            return i
        end
    end
    return nil
end

local function apply_list_state(mode, rows, message, force, priority_turret_id)
    if panel_frame == nil or list_box == nil then
        return
    end
    if mode == "rows" then
        if list_mode == "rows" and panel_model.is_same_turret_list(target_rows, rows) then
            reconcile_same_turret_list(rows)
            pending_apply = nil
            if force then
                -- N2: on a click, handle the clicked row first and in the click's own think
                -- (even if its own dropdown is open, F2), without rebuilding unrelated rows.
                local clicked_idx = find_row_index_by_turret_id(rows, priority_turret_id)
                if clicked_idx ~= nil and clicked_idx <= rendered_count then
                    if dirty_rebuild[clicked_idx] then
                        rebuild_single_row(clicked_idx, target_rows[clicked_idx])
                        pcall(function()
                            list_box.RecalculateChildren()
                        end)
                    elseif dirty_update[clicked_idx] then
                        dirty_update[clicked_idx] = nil
                        update_row_in_place(rendered_rows[clicked_idx], target_rows[clicked_idx])
                        rendered_models[clicked_idx] = target_rows[clicked_idx]
                    end
                elseif clicked_idx == nil then
                    if has_ready_build_work() then
                        step_row_builds()
                    elseif has_dirty_update_work() then
                        step_row_updates()
                    end
                end
            end
            return
        end
        -- F2 & N2: full rebuild happens only when turret ids or their order change (or leaving placeholder),
        -- waiting while any dropdown is open except after the player's own click.
        if not force and is_any_dropdown_open() then
            pending_apply = { mode = "rows", rows = rows }
            return
        end
        start_full_rebuild(rows)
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

local function empty_message_for(list_res)
    if type(list_res) == "table" and type(list_res.turrets) == "table" and #list_res.turrets > 0 then
        return panel_model.NO_LOADERS_TEXT
    end
    return panel_model.NO_TURRETS_TEXT
end

local function apply_list_data(ok_list, list_res, force, priority_turret_id)
    if not ok_list or type(list_res) ~= "table" then
        apply_list_state("error", nil, tostring(list_res or "No submarine loaded."), force)
        return
    end
    local rows = panel_model.build_rows(list_res)
    if #rows == 0 then
        apply_list_state("empty", nil, empty_message_for(list_res), force)
        return
    end
    apply_list_state("rows", rows, nil, force, priority_turret_id)
end

refresh_after_click = function(turret_id, changed_ids)
    if panel_frame == nil or list_box == nil then
        return
    end
    local start_t = get_real_clock()
    -- The click draws from published data, which already holds anything still queued.
    queued_data = nil
    pending_apply = nil
    read_status()
    last_result_seq = last_event_seq or 0
    -- O2: the type's other rows first; they are drawn in later thinks, the clicked row in this one.
    for _, id in ipairs(changed_ids or {}) do
        if id ~= turret_id then
            api.panel_refresh_row(id)
        end
    end
    local ok_list, list_res = api.panel_refresh_row(turret_id)
    if ok_list and list_res == nil then
        apply_list_state("reading", nil, READING_TEXT, true)
    else
        apply_list_data(ok_list, list_res, true, turret_id)
    end
    update_title_and_footer()
    record_step_time(start_t)
end

-- F3 & N1-N2: unpacks a finished pass outside the scan's think. For an unchanged turret list, classifies
-- built rows into dirty_rebuild / dirty_update (later thinks build/rebuild <= ROWS_PER_BUILD or update
-- <= ROWS_PER_THINK rows each); for a new turret list or initial draw, starts a spread build (1-2 rows).
local function step_queued_data()
    local data = queued_data
    queued_data = nil
    local rows = panel_model.build_rows(data)
    if #rows == 0 then
        apply_list_state("empty", nil, empty_message_for(data), false)
    else
        apply_list_state("rows", rows, nil, false)
    end
    update_title_and_footer()
end

local function step_refresh()
    if panel_frame == nil or list_box == nil then
        return
    end
    local start_t = get_real_clock()
    local did_work = false

    -- Apply a deferred full rebuild or placeholder switch as soon as all dropdowns close (F2).
    if pending_apply ~= nil and not is_any_dropdown_open() then
        local deferred = pending_apply
        pending_apply = nil
        apply_list_state(deferred.mode, deferred.rows, deferred.message, false)
        record_step_time(start_t)
        return
    end

    if queued_data ~= nil then
        step_queued_data()
        record_step_time(start_t)
        return
    end

    if has_ready_build_work() then
        step_row_builds()
        record_step_time(start_t)
        return
    end

    if has_dirty_update_work() then
        step_row_updates()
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
            -- H4: the finished pass is newer than any deferred full rebuild, so that change is dropped.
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
            GUI.RectTransform(Vector2(0.70, 0.78), parent_rect, GUI.Anchor.Center),
            nil,
            COLOR_PANEL_BG
        )
        -- Already attached to the screen, so known to close_panel before anything else here can fail.
        panel_frame = frame
        frame.CanBeFocused = true
        set_all_state_colors(frame, COLOR_PANEL_BG)
        build_border_frames(frame.RectTransform, COLOR_PANEL_BORDER, 0.002, 0.003)

        local root = GUI.LayoutGroup(
            GUI.RectTransform(Vector2(0.95, 0.94), frame.RectTransform, GUI.Anchor.Center),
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
        header.RelativeSpacing = 0.015

        local initial_title = panel_title()
        title_block = GUI.TextBlock(
            GUI.RectTransform(Vector2(0.42, 1.0), header.RectTransform),
            initial_title,
            COLOR_TEXT_MAIN,
            GUI.Style.SubHeadingFont or GUI.Style.Font,
            GUI.Alignment.CenterLeft,
            false
        )
        title_block.CanBeFocused = false
        title_block.OverflowClip = true
        shown_title = initial_title

        local mode_btn = GUI.Button(
            GUI.RectTransform(Vector2(0.21, 0.88), header.RectTransform, GUI.Anchor.CenterLeft),
            "",
            GUI.Alignment.Center,
            nil,
            COLOR_CLOSE_BG
        )
        mode_btn.ToolTip = MODE_TOOLTIP
        mode_btn.Font = GUI.Style.SmallFont or GUI.Style.Font
        mode_btn.HoverColor = COLOR_CLOSE_HOVER
        mode_btn.PressedColor = COLOR_CLOSE_PRESSED
        mode_btn.TextColor = COLOR_TEXT_MAIN
        mode_btn.HoverTextColor = COLOR_TEXT_MAIN
        mode_btn.SelectedTextColor = COLOR_TEXT_MAIN
        mode_btn.TextBlock.PressedTextColor = COLOR_TEXT_MAIN
        local mode_borders = build_border_frames(mode_btn.RectTransform, COLOR_PANEL_BORDER, 0.012, 0.05)
        local function show_mode()
            mode_btn.Text = is_type_mode and MODE_TYPE_TEXT or MODE_ONE_TEXT
            local bg = is_type_mode and COLOR_TILE_CHOSEN_BG or COLOR_CLOSE_BG
            mode_btn.Color = bg
            mode_btn.SelectedColor = bg
            set_border_color(mode_borders, is_type_mode and COLOR_CHOSEN_BORDER or COLOR_PANEL_BORDER)
        end
        show_mode()
        mode_btn.OnClicked = function()
            is_type_mode = not is_type_mode
            show_mode()
            return true
        end

        -- M7: header legend naming both marks ("Your choice" orange outline, "Loaded now" green bar).
        local legend_group = GUI.LayoutGroup(
            GUI.RectTransform(Vector2(0.29, 1.0), header.RectTransform),
            true,
            GUI.Anchor.CenterLeft
        )
        legend_group.Stretch = true
        legend_group.RelativeSpacing = 0.03

        local choice_legend = GUI.LayoutGroup(
            GUI.RectTransform(Vector2(0.48, 1.0), legend_group.RectTransform),
            true,
            GUI.Anchor.CenterLeft
        )
        choice_legend.Stretch = true
        choice_legend.RelativeSpacing = 0.06
        local choice_swatch = GUI.Frame(
            GUI.RectTransform(Vector2(0.14, 0.38), choice_legend.RectTransform, GUI.Anchor.CenterLeft),
            nil,
            COLOR_PANEL_BG
        )
        choice_swatch.CanBeFocused = false
        set_all_state_colors(choice_swatch, COLOR_PANEL_BG)
        build_border_frames(choice_swatch.RectTransform, COLOR_CHOSEN_BORDER, 0.14, 0.14)
        local choice_label = GUI.TextBlock(
            GUI.RectTransform(Vector2(0.80, 1.0), choice_legend.RectTransform),
            "Your choice",
            COLOR_TEXT_MUTED,
            GUI.Style.SmallFont or GUI.Style.Font,
            GUI.Alignment.CenterLeft,
            false
        )
        choice_label.CanBeFocused = false

        local loaded_legend = GUI.LayoutGroup(
            GUI.RectTransform(Vector2(0.48, 1.0), legend_group.RectTransform),
            true,
            GUI.Anchor.CenterLeft
        )
        loaded_legend.Stretch = true
        loaded_legend.RelativeSpacing = 0.06
        local loaded_swatch = GUI.Frame(
            GUI.RectTransform(Vector2(0.16, 0.14), loaded_legend.RectTransform, GUI.Anchor.CenterLeft),
            nil,
            COLOR_LOADED_BAR
        )
        loaded_swatch.CanBeFocused = false
        set_all_state_colors(loaded_swatch, COLOR_LOADED_BAR)
        local loaded_label = GUI.TextBlock(
            GUI.RectTransform(Vector2(0.78, 1.0), loaded_legend.RectTransform),
            "Loaded now",
            COLOR_TEXT_MUTED,
            GUI.Style.SmallFont or GUI.Style.Font,
            GUI.Alignment.CenterLeft,
            false
        )
        loaded_label.CanBeFocused = false

        local close_btn = GUI.Button(
            GUI.RectTransform(Vector2(0.05, 0.88), header.RectTransform, GUI.Anchor.CenterRight),
            "X",
            GUI.Alignment.Center,
            nil,
            COLOR_CLOSE_BG
        )
        close_btn.ToolTip = "Close"
        close_btn.Color = COLOR_CLOSE_BG
        close_btn.HoverColor = COLOR_CLOSE_HOVER
        close_btn.SelectedColor = COLOR_CLOSE_BG
        close_btn.PressedColor = COLOR_CLOSE_PRESSED
        close_btn.TextColor = COLOR_TEXT_MAIN
        close_btn.HoverTextColor = COLOR_TEXT_MAIN
        close_btn.SelectedTextColor = COLOR_TEXT_MAIN
        close_btn.TextBlock.PressedTextColor = COLOR_TEXT_MAIN
        build_border_frames(close_btn.RectTransform, COLOR_PANEL_BORDER, 0.04, 0.04)
        close_btn.OnClicked = function()
            close_panel_and_announce()
            return true
        end

        list_box = GUI.ListBox(
            GUI.RectTransform(Vector2(1.0, 0.84), root.RectTransform)
        )
        list_box.Spacing = 6

        -- M9: single-line footer (last result or newest event when newer, plus disabled-round note).
        footer_block = GUI.TextBlock(
            GUI.RectTransform(Vector2(1.0, 0.05), root.RectTransform),
            "",
            COLOR_TEXT_MUTED,
            GUI.Style.SmallFont or GUI.Style.Font,
            GUI.Alignment.CenterLeft,
            false
        )
        footer_block.CanBeFocused = false
        footer_block.OverflowClip = true
        shown_footer_text = ""

        -- F2: lay out root, header, and legend groups top-down in the same tick before first draw.
        root.Recalculate()
        header.Recalculate()
        title_block.SetTextPos()
        legend_group.Recalculate()
        choice_legend.Recalculate()
        loaded_legend.Recalculate()

        -- F6: first open shows "Reading turrets..." at once; reopen starts drawing the last known rows at once.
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
        close_panel_and_announce()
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
            close_panel_and_announce()
            return
        end

        -- Without the Before patch the same Escape has already opened the pause menu: close the panel under it.
        if not escape_patch_active and not was_blocked and is_escape_hit() and GUI.PauseMenuOpen == true then
            close_panel_and_announce()
            return
        end

        if is_toggle_key_hit() and not blocked_now then
            close_panel_and_announce()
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

local function reset_panel_session_state()
    last_result = ""
    last_result_seq = -1
    last_event_seq = nil
    selected_bots = {}
    error_times = {}
    last_status_events = {}
    last_swap_disabled = false
    icon_cache = {}
end

local function on_round_end()
    close_panel()
    reset_panel_session_state()
end

local function on_stop()
    close_panel()
    reset_panel_session_state()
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
    log_line("panel Escape patch unavailable ("
        .. tostring(esc_err) .. "); Escape closes the panel but also opens the pause menu")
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
