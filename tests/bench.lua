-- Benchmark for Turret Ammo Orders (M11 & N4), runnable on reference Lua or MoonSharp:
--   lua tests/bench.lua
--   pwsh -NoProfile -File tools/run_moonsharp.ps1 tests/bench.lua
-- Loads the mod through strict game/GUI stubs on a 3,800-item, 15-turret submarine and prints ms for:
-- idle think, first scan (scan steps and draw steps apart), steady pass (scan steps and draw steps apart),
-- opening the panel with data (worst single think + thinks), a click that shows Send on row 3,
-- building one row, an in-place update of all rows, Send, a gunner decision, a second of one gunner (mismatched and
-- satisfied), and the same two for a refill gunner (the six-slot railgun loader, S1 and S2).
-- Not part of tests/run_tests.lua.

local script_dir = (arg and arg[0] or ""):match("^(.*)[/\\][^/\\]*$") or "."
local mod_lua_dir = script_dir .. "/../TurretAmmoOrders/Lua"
if package.path == nil then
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

local real_print = print
local clock = 0.0
local hook_adds = {}
local patches = {}

-- Strict stubs matching baro-src members (refuse unknown reads/writes).
local STRICT_GUI = {
    Common = {
        _kind = true, _style = true, _color = true, _font = true, _align = true, _wrap = true,
        _horizontal = true, _child_anchor = true, _elem_count = true, _items = true, _scale_to_fit = true,
        RectTransform = true, Parent = true, Children = true,
        CanBeFocused = true, Visible = true, Enabled = true, Selected = true,
        Color = true, HoverColor = true, SelectedColor = true, PressedColor = true, DisabledColor = true,
        OutlineColor = true, OutlineThickness = true, ToolTip = true, Font = true,
        ClearChildren = true, RemoveChild = true, AddToGUIUpdateList = true,
    },
    Frame = {},
    ListBoxContent = {},
    LayoutGroup = {
        IsHorizontal = true, Stretch = true, RelativeSpacing = true, AbsoluteSpacing = true,
        ChildAnchor = true, NeedsToRecalculate = true, Recalculate = true,
    },
    TextBlock = {
        Text = true, TextColor = true, HoverTextColor = true, PressedTextColor = true,
        SelectedTextColor = true, HoverSelectedTextColor = true, DisabledTextColor = true,
        Wrap = true, OverflowClip = true, Shadow = true, TextScale = true, Padding = true,
        OverrideTextColor = true, SetTextPos = true,
    },
    Button = {
        Text = true, TextBlock = true, Frame = true,
        TextColor = true, HoverTextColor = true, SelectedTextColor = true, DisabledTextColor = true,
        OnClicked = true, CanBeSelected = true, PlaySoundOnSelect = true,
    },
    Image = {
        Sprite = true, Scale = true, Rotation = true, SourceRect = true,
        LoadAsynchronously = true, OverrideState = true,
    },
    ListBox = {
        Content = true, ContentBackground = true, BarScroll = true, Spacing = true, Padding = true,
        RecalculateChildren = true, UpdateScrollBarSize = true,
    },
    DropDown = {
        Text = true, Button = true, ButtonEnabled = true, Dropped = true,
        SelectedData = true, SelectedIndex = true, OnSelected = true,
        AddItem = true, Select = true, SelectItem = true,
    },
}

local STRICT_RT = {
    _owner = true, _rt = true, _size = true, _anchor = true,
    Parent = true, RelativeSize = true, RelativeOffset = true, NonScaledSize = true,
    MinSize = true, MaxSize = true, AbsoluteOffset = true, IsFixedSize = true,
    Resize = true, RecalculateChildren = true,
}

local function make_color(r, g, b, a)
    local backing = { R = r, G = g, B = b, A = a ~= nil and a or 255 }
    return setmetatable({}, {
        __index = function(_, k)
            if backing[k] == nil then error("unknown Color member: " .. tostring(k), 2) end
            return backing[k]
        end,
        __newindex = function(_, k) error("Color member read-only: " .. tostring(k), 2) end,
    })
end

local function make_vec2(x, y)
    local backing = { X = x, Y = y }
    return setmetatable({}, {
        __index = function(_, k)
            if k ~= "X" and k ~= "Y" then error("unknown Vector2 member: " .. tostring(k), 2) end
            return backing[k]
        end,
        __newindex = function(_, k, v)
            if k ~= "X" and k ~= "Y" then error("unknown Vector2 member: " .. tostring(k), 2) end
            backing[k] = v
        end,
    })
end

local function make_rt(size, parent_rt, anchor)
    local backing = {
        _size = size, _owner = parent_rt and parent_rt._owner or nil, _anchor = anchor,
        RelativeSize = size, RelativeOffset = make_vec2(0, 0),
    }
    return setmetatable({}, {
        __index = function(_, k)
            if not STRICT_RT[k] then error("unknown RectTransform member: " .. tostring(k), 2) end
            return backing[k]
        end,
        __newindex = function(_, k, v)
            if not STRICT_RT[k] then error("unknown RectTransform member: " .. tostring(k), 2) end
            backing[k] = v
        end,
    })
end

local function make_widget(kind, rt, initial)
    local allowed = STRICT_GUI[kind]
    if allowed == nil then error("unknown widget kind: " .. tostring(kind), 2) end
    local backing = initial or {}
    backing._kind = kind
    backing.Children = {}
    backing.Parent = rt and rt._owner or nil
    if backing.CanBeFocused == nil then backing.CanBeFocused = true end
    if backing.Visible == nil then backing.Visible = true end
    if backing.Enabled == nil then backing.Enabled = true end
    local w = setmetatable({}, {
        __index = function(_, k)
            if not STRICT_GUI.Common[k] and not allowed[k] then
                error("unknown member '" .. tostring(k) .. "' on GUI" .. kind, 2)
            end
            return backing[k]
        end,
        __newindex = function(_, k, v)
            if not STRICT_GUI.Common[k] and not allowed[k] then
                error("unknown member '" .. tostring(k) .. "' on GUI" .. kind, 2)
            end
            backing[k] = v
        end,
    })
    local rt_obj = make_rt(rt and rt._size or nil, rt, rt and rt._anchor or nil)
    rt_obj._owner = w
    rt_obj._rt = rt
    backing.RectTransform = rt_obj
    if backing.Parent ~= nil and backing.Parent.Children ~= nil then
        backing.Parent.Children[#backing.Parent.Children + 1] = w
    end
    backing.ClearChildren = function() backing.Children = {} end
    backing.RemoveChild = function(child)
        local kept = {}
        for _, c in ipairs(backing.Children) do
            if c ~= child then kept[#kept + 1] = c end
        end
        backing.Children = kept
    end
    if kind == "TextBlock" then
        backing.SetTextPos = function() end
    end
    if kind == "LayoutGroup" then
        backing.Recalculate = function() end
    end
    backing.AddToGUIUpdateList = function() end
    return w
end

local function make_enum(name, vals)
    local m = {}
    for _, v in ipairs(vals) do m[v] = v end
    return setmetatable({}, {
        __index = function(_, k)
            if m[k] == nil then error("unknown " .. name .. ": " .. tostring(k), 2) end
            return m[k]
        end,
    })
end

-- Build 3,800-item, 15-turret submarine fixture.
local prefab_map = {}
local function add_prefab(id, name, tags)
    local tag_set = {}
    for _, t in ipairs(tags or {}) do tag_set[string.lower(t)] = true end
    local p = {
        Identifier = { Value = id },
        Name = { Value = name },
        Tags = tags or {},
        InventoryIcon = { _sprite_id = id },
        InventoryIconColor = { R = 255, G = 255, B = 255, A = 255 },
        Sprite = { _sprite_id = id },
        SpriteColor = { R = 255, G = 255, B = 255, A = 255 },
        _tag_set = tag_set,
    }
    prefab_map[id] = p
    return p
end

add_prefab("coilgunammobox", "Coilgun Ammunition Box", { "coilgunammo", "ammobox" })
add_prefab("physicoriumammobox", "Physicorium Coilgun Ammunition Box", { "coilgunammo", "ammobox" })
add_prefab("coilgunammoboxpiercing", "Piercing Coilgun Ammunition Box", { "coilgunammo", "ammobox" })
add_prefab("coilgunammoboxexplosive", "Explosive Coilgun Ammunition Box", { "coilgunammo", "ammobox" })
add_prefab("chaingunammobox", "Chaingun Ammunition Box", { "chaingunammo", "ammobox" })
add_prefab("chaingunammoboxshredder", "Shredder Chaingun Ammunition Box", { "chaingunammo", "ammobox" })
add_prefab("flakcannonammobox", "Spreader Flak Shells Box", { "flakcannonammo", "ammobox" })
add_prefab("flakcannonammoboxexplosive", "Explosive Flak Shells Box", { "flakcannonammo", "ammobox" })
add_prefab("pulselaserammobox", "Pulse Laser Fuel Box", { "pulselaserammo", "ammobox" })
add_prefab("pulselaserammobox_emp", "EMP Pulse Fuel Box", { "pulselaserammo", "ammobox" })
add_prefab("railgunshell", "Railgun Shell", { "railgunammo" })
add_prefab("nuclearshell", "Nuclear Railgun Shell", { "railgunammo" })

local non_ammo_names = {
    "wire", "steelcabinet", "lamp", "bandage", "wrench",
    "oxygentank", "divingmask", "junctionbox", "door", "pump",
}
for _, nid in ipairs(non_ammo_names) do
    add_prefab(nid, nid, { "smallitem" })
end

local sub_items = {}
local sub_item_count = 0
local main_sub = { ID = 1001, GetItems = function() return sub_items end }
local function push_item(it)
    sub_item_count = sub_item_count + 1
    sub_items[sub_item_count] = it
    return it
end

local seq_id = 10000
local function next_id()
    seq_id = seq_id + 1
    return seq_id
end

local function make_item(opts)
    local tags = {}
    for _, t in ipairs(opts.tags or {}) do tags[#tags + 1] = t end
    local item = {
        ID = opts.id or next_id(),
        Name = opts.name or opts.prefab_id,
        Prefab = opts.prefab or prefab_map[opts.prefab_id] or add_prefab(opts.prefab_id, opts.prefab_id, opts.tags),
        Submarine = opts.submarine or main_sub,
        Condition = opts.condition ~= nil and opts.condition or 100,
        ConditionPercentage = opts.condition ~= nil and opts.condition or 100,
        Removed = false,
        Container = opts.container,
        ContainedItems = opts.contained or {},
        linkedTo = opts.linked_to or {},
        WorldPosition = { X = opts.x or 0, Y = opts.y or 0 },
        _tags = tags,
        _components = opts.components or {},
    }
    item.Tags = table.concat(item._tags, ",")
    item.GetTags = function()
        local out = {}
        for i, t in ipairs(item._tags) do out[i] = { Value = t } end
        return out
    end
    item.HasTag = function(tag)
        local target = string.lower(type(tag) == "table" and tag.Value or tostring(tag))
        for _, t in ipairs(item._tags) do
            if string.lower(t) == target then return true end
        end
        return false
    end
    item.AddTag = function(tag)
        local s = type(tag) == "table" and tag.Value or tostring(tag)
        local low = string.lower(s)
        for _, t in ipairs(item._tags) do
            if string.lower(t) == low then return end
        end
        item._tags[#item._tags + 1] = s
        item.Tags = table.concat(item._tags, ",")
    end
    item.RemoveTag = function(tag)
        local target = string.lower(type(tag) == "table" and tag.Value or tostring(tag))
        local kept = {}
        for _, t in ipairs(item._tags) do
            if string.lower(t) ~= target then kept[#kept + 1] = t end
        end
        item._tags = kept
        item.Tags = table.concat(item._tags, ",")
    end
    item.GetComponentString = function(name) return item._components[name] end
    item.IgnoreByAI = function() return false end
    item.IsInteractable = function() return true end
    return item
end

local function make_box(pid, cond, x)
    local p = prefab_map[pid]
    return make_item({
        name = p.Name.Value, prefab_id = pid, prefab = p, tags = p.Tags,
        condition = cond or 100, x = x or 10,
    })
end

local shell_count_reads = 0
local function make_loader(name, pid, cap, accept_tag, x, contained, tags)
    local cont = { Capacity = cap }
    cont.CanBeContained = function(item_or_prefab)
        if item_or_prefab == nil then return false end
        if item_or_prefab._tag_set ~= nil then return item_or_prefab._tag_set[accept_tag] == true end
        if item_or_prefab.HasTag ~= nil then return item_or_prefab.HasTag(accept_tag) end
        return false
    end
    local loader = make_item({
        name = name, prefab_id = pid, tags = tags or { "turretammosource" },
        components = { ItemContainer = cont }, contained = contained or {}, x = x,
    })
    cont.Inventory = {
        GetItemAt = function(slot)
            if type(slot) ~= "number" or slot < 0 or slot >= cap then
                return nil
            end
            return loader.ContainedItems[slot + 1]
        end,
        TryPutItem = function() return false end,
    }
    -- The game keeps the number of usable items in a container; the mod reads it each frame for a watched loader (S2).
    setmetatable(cont, {
        __index = function(_, key)
            if key ~= "ContainedNonBrokenItemCount" then return nil end
            shell_count_reads = shell_count_reads + 1
            local usable = 0
            for _, held in ipairs(loader.ContainedItems) do
                if held.Condition > 0 then usable = usable + 1 end
            end
            return usable
        end,
    })
    for _, b in ipairs(contained or {}) do b.Container = loader end
    return loader, cont
end

local function make_turret(name, pid, loaders)
    local tcomp = { User = nil }
    local turret = make_item({
        name = name, prefab_id = pid, tags = { "turret" },
        components = { Turret = tcomp }, linked_to = loaders or {},
    })
    tcomp.Item = turret
    return turret, tcomp
end

local bot_seq = 100
local function make_bot(name)
    bot_seq = bot_seq + 1
    local objs = {}
    local obj_mgr
    obj_mgr = {
        _objectives = objs,
        Objectives = objs,
        CurrentOrders = {},
        IsOrder = function() return false end,
        AddObjective = function() end,
    }
    return {
        ID = bot_seq, Name = name, IsBot = true, IsOnPlayerTeam = true,
        IsDead = false, Removed = false,
        AIController = { IgnoredItems = {}, ObjectiveManager = obj_mgr },
    }
end

local bot_alice = make_bot("Alice")
local bot_bob = make_bot("Bob")
local bot_carl = make_bot("Carl")

local single_loaded_boxes = {}

-- 15 turrets: 2 sharing a coilgun loader, 4 coilguns, 3 chainguns, 2 flaks, 2 pulse lasers, 1 railgun, 1 hardpoint.
local sh_loaded = push_item(make_box("coilgunammobox", 80, 10))
single_loaded_boxes[#single_loaded_boxes + 1] = sh_loaded
local sh_loader = push_item(make_loader("Shared Coilgun Loader", "coilgunloader", 1, "coilgunammo", 10, { sh_loaded }))
local t1, t1_comp = make_turret("Coilgun", "coilgun", { sh_loader })
t1_comp.User = bot_alice
push_item(t1)
local t2 = push_item(make_turret("Coilgun", "coilgun", { sh_loader }))
local _ = t2

local send_turret = nil
local gunner_turret = t1
local gunner_comp = t1_comp

for i = 3, 6 do
    local b = push_item(make_box("coilgunammobox", 80, i * 10))
    single_loaded_boxes[#single_loaded_boxes + 1] = b
    local l = push_item(make_loader("Coilgun Loader", "coilgunloader", 1, "coilgunammo", i * 10, { b }))
    local t = push_item(make_turret("Coilgun", "coilgun", { l }))
    if i == 3 then
        send_turret = t
        t.AddTag("ammowant:physicoriumammobox")
    end
end
for i = 7, 9 do
    local b = push_item(make_box("chaingunammobox", 90, i * 10))
    single_loaded_boxes[#single_loaded_boxes + 1] = b
    local l = push_item(make_loader("Chaingun Loader", "chaingunloader", 1, "chaingunammo", i * 10, { b }))
    push_item(make_turret("Chaingun", "chaingun", { l }))
end
for i = 10, 11 do
    local b = push_item(make_box("flakcannonammobox", 75, i * 10))
    single_loaded_boxes[#single_loaded_boxes + 1] = b
    local l = push_item(make_loader("Flak Loader", "flakcannonloader", 1, "flakcannonammo", i * 10, { b }))
    push_item(make_turret("Flak Cannon", "flakcannon", { l }))
end
for i = 12, 13 do
    local b = push_item(make_box("pulselaserammobox", 65, i * 10))
    single_loaded_boxes[#single_loaded_boxes + 1] = b
    local l = push_item(make_loader("Pulse Laser Loader", "pulselaserloader", 1, "pulselaserammo", i * 10, { b }))
    push_item(make_turret("Pulse Laser", "pulselaser", { l }))
end
-- The six-slot railgun loader carries the tags of the game's own (the mod acts on it as a refill loader, S1).
local rail_b = push_item(make_box("railgunshell", 100, 140))
local rail_l = push_item(make_loader(
    "Railgun Loader", "railgunloadersmall", 6, "railgunammo", 140, { rail_b },
    { "railgunequipment", "railgunammosource", "turretammosource", "railgunammoloader" }
))
local rail_turret, rail_comp = make_turret("Railgun", "railgun", { rail_l })
push_item(rail_turret)
push_item(make_turret("Turret Hardpoint", "turrethardpoint", {}))

-- Free ammo boxes aboard.
local spare_boxes = {
    "coilgunammobox", "coilgunammobox", "physicoriumammobox", "physicoriumammobox", "physicoriumammobox",
    "coilgunammoboxpiercing", "coilgunammoboxpiercing", "coilgunammoboxexplosive",
    "chaingunammobox", "chaingunammoboxshredder", "chaingunammoboxshredder",
    "flakcannonammobox", "flakcannonammoboxexplosive",
    "pulselaserammobox", "pulselaserammobox_emp",
    "railgunshell", "nuclearshell",
}
for idx, pid in ipairs(spare_boxes) do
    push_item(make_box(pid, 100, 20 + idx * 5))
end

-- Fill to exactly 3,800 items.
while sub_item_count < 3800 do
    local nid = non_ammo_names[(sub_item_count % #non_ammo_names) + 1]
    push_item(make_item({ name = nid, prefab_id = nid, prefab = prefab_map[nid], tags = { "smallitem" } }))
end

-- Wire up game & GUI globals.
CLIENT = true
SERVER = false
Game = {
    IsSingleplayer = true,
    IsMultiplayer = false,
    RoundStarted = true,
    Paused = false,
    AddCommand = function() end,
    RemoveCommand = function() end,
}
Timer = { GetTime = function() return clock end }
Submarine = { MainSub = main_sub }
Character = {
    CharacterList = { bot_alice, bot_bob, bot_carl },
    Controlled = { ID = 1, Name = "Captain" },
}
ItemPrefab = { Prefabs = prefab_map }
Identifier = function(s) return { Value = tostring(s) } end
Hook = {
    HookMethodType = { Before = "Before", After = "After" },
    Add = function(ev, id, fn) hook_adds[ev .. "/" .. id] = fn end,
    Patch = function(id, cls, method, a4, a5)
        local cb = type(a4) == "function" and a4 or a5
        patches[id] = { id = id, cls = cls, method = method, callback = cb }
    end,
    RemovePatch = function(id) patches[id] = nil end,
}
local list_registered = false
local OBJECTIVE_LIST_TYPE = "System.Collections.Generic.List`1[[Barotrauma.AIObjective, Barotrauma]]"
LuaUserData = {
    RegisterType = function(t)
        if t == OBJECTIVE_LIST_TYPE then
            list_registered = true
            for _, bot in ipairs(Character.CharacterList) do
                local raw = bot.AIController.ObjectiveManager._objectives
                bot.AIController.ObjectiveManager.Objectives = {
                    Add = function(obj) raw[#raw + 1] = obj end,
                }
            end
        end
    end,
    UnregisterType = function(t)
        if t == OBJECTIVE_LIST_TYPE then
            list_registered = false
            for _, bot in ipairs(Character.CharacterList) do
                bot.AIController.ObjectiveManager.Objectives = bot.AIController.ObjectiveManager._objectives
            end
        end
    end,
    CreateStatic = function(cls)
        if cls == "Barotrauma.AIObjectiveMoveItem" then
            return {
                __new = function(ch, box, mgr, _, cont)
                    return {
                        character = ch, box = box, mgr = mgr, container = cont,
                        Abandon = false, IsCompleted = false,
                    }
                end,
            }
        end
        if cls == "Barotrauma.DebugConsole" then
            return { Paused = false }
        end
        return {}
    end,
    TypeOf = function() return "" end,
}
local _ = list_registered

Vector2 = make_vec2
Color = make_color
Keys = { F6 = "F6", Escape = "Escape" }
PlayerInput = { KeyHit = function() return false end }
local screen_children = {}
local screen_frame = {
    Children = screen_children,
    RemoveChild = function(child)
        for i = #screen_children, 1, -1 do
            if screen_children[i] == child then table.remove(screen_children, i) end
        end
    end,
}
screen_frame.RectTransform = { _owner = screen_frame }
GUI = {
    Anchor = make_enum("Anchor", {
        "TopLeft", "TopCenter", "TopRight",
        "CenterLeft", "Center", "CenterRight",
        "BottomLeft", "BottomCenter", "BottomRight",
    }),
    Alignment = make_enum("Alignment", {
        "TopLeft", "TopCenter", "TopRight",
        "CenterLeft", "Center", "CenterRight",
        "BottomLeft", "BottomCenter", "BottomRight",
    }),
    Style = { Font = "Font", SubHeadingFont = "SubHeadingFont", SmallFont = "SmallFont" },
    KeyboardDispatcher = { Subscriber = nil },
    InputBlockingMenuOpen = false,
    PauseMenuOpen = false,
    SettingsMenuOpen = false,
    Screen = { Selected = { Frame = screen_frame } },
    RectTransform = make_rt,
    Frame = function(rt, style, color) return make_widget("Frame", rt, { _style = style, Color = color }) end,
    LayoutGroup = function(rt, is_h, anchor)
        return make_widget("LayoutGroup", rt, { _horizontal = is_h, _child_anchor = anchor })
    end,
    TextBlock = function(rt, text, color, font, align, wrap, style)
        local tb
        tb = make_widget("TextBlock", rt, {
            Text = text, TextColor = color, HoverTextColor = color, SelectedTextColor = color,
            DisabledTextColor = color, _color = color, _font = font, _align = align,
            _wrap = wrap, _style = style, OverflowClip = false, Shadow = false,
        })
        tb.OverrideTextColor = function(c)
            tb.TextColor = c; tb.HoverTextColor = c; tb.SelectedTextColor = c; tb.DisabledTextColor = c
        end
        return tb
    end,
    Image = function(rt, sprite, scale_to_fit)
        return make_widget("Image", rt, { Sprite = sprite, _scale_to_fit = scale_to_fit, LoadAsynchronously = false })
    end,
    Button = function(rt, text, align, style, color)
        local bf = make_widget("Frame", nil, { _style = style, Color = color, CanBeFocused = false })
        local btb
        btb = make_widget("TextBlock", nil, { Text = text, Wrap = false, OverflowClip = false, CanBeFocused = false })
        btb.OverrideTextColor = function(c)
            btb.TextColor = c; btb.HoverTextColor = c; btb.SelectedTextColor = c; btb.DisabledTextColor = c
        end
        return make_widget("Button", rt, {
            Text = text, TextBlock = btb, Frame = bf, Color = color,
            _align = align, _style = style, Selected = false, Enabled = true,
        })
    end,
    ListBox = function(rt)
        local content = make_widget("ListBoxContent", nil, {})
        return make_widget("ListBox", rt, {
            Content = content, BarScroll = 0, Spacing = 0,
            RecalculateChildren = function() end, UpdateScrollBarSize = function() end,
        })
    end,
    DropDown = function(rt, text, elem_count)
        local dd = make_widget("DropDown", rt, {
            Text = text, _elem_count = elem_count, _items = {},
            SelectedData = nil, Dropped = false, ButtonEnabled = true,
        })
        dd.AddItem = function(label, data) dd._items[#dd._items + 1] = { label = label, data = data } end
        dd.Select = function(zero_idx)
            local item = dd._items[zero_idx + 1]
            if item ~= nil then dd.SelectedData = item.data; dd.Text = item.label end
        end
        return dd
    end,
}

local toggle_hit = false
SettingControl = { _type = "SettingControl" }
SettingBase = { Boolean = { _type = "Boolean" } }
local pkgs = { { Name = "Turret Ammo Orders" } }
local pkg_i = 0
ContentPackageManager = {
    EnabledPackages = { All = function() pkg_i = pkg_i + 1; return pkgs[pkg_i] end },
}
ConfigService = {
    TryGetConfig = function(kind, _, name)
        if kind == SettingControl and name == "PanelKey" then
            return true, { IsHit = function() return toggle_hit end }
        end
        if kind == SettingBase.Boolean and name == "PauseOnOpen" then
            return true, { Value = false }
        end
        return false, nil
    end,
}

-- Load mod with quiet print during setup/benchmarking.
print = function() end
dofile(mod_lua_dir .. "/Autorun/turretammo.lua")
TurretAmmoOrders.clock = os.clock
dofile(mod_lua_dir .. "/Autorun/turretammo_panel.lua")

local core_think = hook_adds["think/turretammo.think"]
local panel_think = hook_adds["think/turretammo.panel.think"]
local crew_patch = patches["turretammo.crewaioperate.before"].callback

local SHOWN_ROWS = 14 -- 15 turrets minus 1 no-loader hardpoint (M1).

-- 1. Idle think (panel closed, core + panel think).
local IDLE_ITERS = 1000
local t_start = os.clock()
for i = 1, IDLE_ITERS do
    clock = i * (1 / 60)
    core_think()
    panel_think()
end
local idle_ms = ((os.clock() - t_start) * 1000) / IDLE_ITERS

local function find_list_box()
    local function walk(node)
        if node == nil then return nil end
        if node._kind == "ListBox" then return node end
        for _, c in ipairs(node.Children or {}) do
            local hit = walk(c)
            if hit ~= nil then return hit end
        end
        return nil
    end
    return walk(screen_children[1])
end

-- 2. First scan (scan steps and draw steps reported apart, N4).
clock = 100.0
local first_scan_steps = 0
local first_scan_worst_ms = 0
local first_scan_total_ms = 0
toggle_hit = true
local s0 = os.clock()
panel_think()
local dt0 = (os.clock() - s0) * 1000
toggle_hit = false
first_scan_steps = first_scan_steps + 1
first_scan_total_ms = first_scan_total_ms + dt0
if dt0 > first_scan_worst_ms then first_scan_worst_ms = dt0 end

local function has_published()
    local ok, snap = TurretAmmoOrders.panel_snapshot()
    return ok and snap ~= nil
end

for _ = 1, 500 do
    if has_published() then break end
    clock = clock + (1 / 60)
    local t0 = os.clock()
    panel_think()
    local dt = (os.clock() - t0) * 1000
    first_scan_steps = first_scan_steps + 1
    first_scan_total_ms = first_scan_total_ms + dt
    if dt > first_scan_worst_ms then first_scan_worst_ms = dt end
end

local first_draw_steps = 0
local first_draw_worst_ms = 0
local first_draw_total_ms = 0
local first_lb = find_list_box()
for _ = 1, 50 do
    local prev_rows = #first_lb.Content.Children
    if prev_rows >= SHOWN_ROWS then break end
    clock = clock + (1 / 60)
    local t0 = os.clock()
    panel_think()
    local dt = (os.clock() - t0) * 1000
    local now_rows = #first_lb.Content.Children
    assert(now_rows - prev_rows <= 2, "N1 violation: first draw built more than 2 rows in one think")
    first_draw_steps = first_draw_steps + 1
    first_draw_total_ms = first_draw_total_ms + dt
    if dt > first_draw_worst_ms then first_draw_worst_ms = dt end
end
assert(#first_lb.Content.Children == SHOWN_ROWS,
    "expected " .. tostring(SHOWN_ROWS) .. " rows, got " .. tostring(#first_lb.Content.Children))

-- 3. Steady pass (scan steps and draw steps reported apart, N4).
local steady_scan_worst_ms = 0
local steady_scan_total_ms = 0
local steady_scan_steps = 0
local prev_completed = select(2, TurretAmmoOrders.panel_snapshot()).completed_at
clock = clock + 2.0
for _ = 1, 500 do
    local t0 = os.clock()
    panel_think()
    local dt = (os.clock() - t0) * 1000
    steady_scan_steps = steady_scan_steps + 1
    steady_scan_total_ms = steady_scan_total_ms + dt
    if dt > steady_scan_worst_ms then steady_scan_worst_ms = dt end
    local snap = select(2, TurretAmmoOrders.panel_snapshot())
    if snap ~= nil and snap.completed_at ~= prev_completed then break end
    clock = clock + (1 / 60)
end
local steady_draw_worst_ms = 0
local steady_draw_total_ms = 0
local steady_draw_steps = 0
-- 1 model unpack + ceil(14/4) = 4 in-place update thinks = 5 draw steps.
for _ = 1, 5 do
    clock = clock + (1 / 60)
    local t0 = os.clock()
    panel_think()
    local dt = (os.clock() - t0) * 1000
    steady_draw_steps = steady_draw_steps + 1
    steady_draw_total_ms = steady_draw_total_ms + dt
    if dt > steady_draw_worst_ms then steady_draw_worst_ms = dt end
end

-- 4. Opening the panel with data (N1 & N4: worst single think + number of thinks; also pure build-one-row).
local OPEN_ITERS = 20
local open_worst_sum_ms = 0
local open_total_sum_ms = 0
local open_thinks = 0
local build_row_total_ms = 0
local build_row_count = 0
for _ = 1, OPEN_ITERS do
    -- Close panel
    toggle_hit = true
    panel_think()
    toggle_hit = false
    -- Time opening think with data (builds 1-2 rows, N1).
    toggle_hit = true
    local t0 = os.clock()
    panel_think()
    local dt = (os.clock() - t0) * 1000
    toggle_hit = false
    local lb = find_list_box()
    assert(#lb.Content.Children == 1 or #lb.Content.Children == 2,
        "N1 violation: opening with data should build 1 or 2 rows, got " .. tostring(#lb.Content.Children))
    local iter_worst = dt
    local iter_total = dt
    local iter_thinks = 1
    while #lb.Content.Children < SHOWN_ROWS do
        local prev_rows = #lb.Content.Children
        clock = clock + (1 / 60)
        local td0 = os.clock()
        panel_think()
        local dtd = (os.clock() - td0) * 1000
        local added = #lb.Content.Children - prev_rows
        assert(added > 0 and added <= 2, "N1 violation: built " .. tostring(added) .. " rows in one think")
        iter_thinks = iter_thinks + 1
        iter_total = iter_total + dtd
        build_row_total_ms = build_row_total_ms + dtd
        build_row_count = build_row_count + added
        if dtd > iter_worst then iter_worst = dtd end
    end
    open_worst_sum_ms = open_worst_sum_ms + iter_worst
    open_total_sum_ms = open_total_sum_ms + iter_total
    open_thinks = iter_thinks
end
local open_worst_ms = open_worst_sum_ms / OPEN_ITERS
local open_total_ms = open_total_sum_ms / OPEN_ITERS
local build_one_row_ms = build_row_total_ms / build_row_count

-- 5. Click that makes Send appear on row 3 (N2 & N4: rebuilds row 3 only, other rows untouched).
local function find_tile_for_row(row_idx, tip_prefix)
    local lb = find_list_box()
    if lb == nil then return nil end
    local row_frame = lb.Content.Children[row_idx]
    local function find_btn(node)
        if node == nil then return nil end
        if node._kind == "Button" and type(node.ToolTip) == "string"
            and string.sub(node.ToolTip, 1, #tip_prefix) == tip_prefix then
            return node
        end
        for _, c in ipairs(node.Children or {}) do
            local hit = find_btn(c)
            if hit ~= nil then return hit end
        end
        return nil
    end
    return find_btn(row_frame)
end

local function row_has_send_button(row_frame)
    local function walk(node)
        if node == nil then return false end
        if node._kind == "Button" and node.Text == "Send" then return true end
        for _, c in ipairs(node.Children or {}) do
            if walk(c) then return true end
        end
        return false
    end
    return walk(row_frame)
end

-- Clear row 3's initial choice so each timed click sets it and makes Send appear.
find_tile_for_row(3, "Physicorium Coilgun Ammunition Box").OnClicked()
for _ = 1, 5 do
    clock = clock + (1 / 60)
    panel_think()
end

local CLICK_SEND_ITERS = 20
local click_send_total_ms = 0
for _ = 1, CLICK_SEND_ITERS do
    local lb = find_list_box()
    local row_frames = lb.Content.Children
    local saved_frames = {}
    local saved_first_child = {}
    for i = 1, SHOWN_ROWS do
        saved_frames[i] = row_frames[i]
        saved_first_child[i] = row_frames[i].Children[1]
    end
    assert(not row_has_send_button(row_frames[3]), "setup: row 3 should not show Send before click")
    local tile = find_tile_for_row(3, "Physicorium Coilgun Ammunition Box")
    local t0 = os.clock()
    tile.OnClicked()
    click_send_total_ms = click_send_total_ms + (os.clock() - t0) * 1000
    assert(row_has_send_button(lb.Content.Children[3]), "N2: click should make Send appear on row 3")
    assert(lb.Content.Children[3] == saved_frames[3], "N2: row 3 should rebuild inside its existing row_frame")
    assert(lb.Content.Children[3].Children[1] ~= saved_first_child[3], "N2: row 3 children should be rebuilt")
    for i = 1, SHOWN_ROWS do
        if i ~= 3 then
            assert(lb.Content.Children[i] == saved_frames[i],
                "N2 violation: row " .. tostring(i) .. " row_frame replaced")
            assert(lb.Content.Children[i].Children[1] == saved_first_child[i],
                "N2 violation: row " .. tostring(i) .. " children rebuilt")
        end
    end
    -- Clear choice outside timed region so Send disappears before next iteration.
    find_tile_for_row(3, "Physicorium Coilgun Ammunition Box").OnClicked()
end
local click_show_send_ms = click_send_total_ms / CLICK_SEND_ITERS
-- Drain any pending no-op row updates from the last click before step 6.
for _ = 1, 5 do
    clock = clock + (1 / 60)
    panel_think()
end

-- 6. In-place update of all rows (mutate all 13 single-slot loaded conditions and measure the draw thinks).
local INPLACE_ITERS = 20
local inplace_total_ms = 0
for iter = 1, INPLACE_ITERS do
    local new_cond = 20 + (iter * 7) % 75
    for _, b in ipairs(single_loaded_boxes) do
        b.Condition = new_cond
        b.ConditionPercentage = new_cond
    end
    local prev_c = select(2, TurretAmmoOrders.panel_snapshot()).completed_at
    local pass_done = false
    clock = clock + 2.0
    for _ = 1, 500 do
        panel_think()
        local snap = select(2, TurretAmmoOrders.panel_snapshot())
        if snap ~= nil and snap.completed_at ~= prev_c then
            pass_done = true
            break
        end
        clock = clock + (1 / 60)
    end
    assert(pass_done, "in-place update: the scan pass never completed")
    -- Time the draw thinks (1 model build + ceil(14/4) = 4 row-update thinks = 5 thinks).
    local t0 = os.clock()
    for _ = 1, 5 do
        clock = clock + (1 / 60)
        panel_think()
    end
    inplace_total_ms = inplace_total_ms + (os.clock() - t0) * 1000
end
local inplace_all_rows_ms = inplace_total_ms / INPLACE_ITERS

-- 7. Send (cached panel path).
TurretAmmoOrders.set(3, "physicoriumammobox", { turret_id = send_turret.ID })
local SEND_ITERS = 50
local send_total_ms = 0
for _ = 1, SEND_ITERS do
    bot_bob.AIController.ObjectiveManager._objectives = {}
    bot_bob.AIController.ObjectiveManager.Objectives = bot_bob.AIController.ObjectiveManager._objectives
    local t0 = os.clock()
    local ok_send, send_msg = TurretAmmoOrders.send(bot_bob.ID, 3, { turret_id = send_turret.ID })
    send_total_ms = send_total_ms + (os.clock() - t0) * 1000
    assert(ok_send == true, "Send was refused: " .. tostring(send_msg))
    -- Clear pending swap outside timed region.
    TurretAmmoOrders.clear(3, { turret_id = send_turret.ID })
    TurretAmmoOrders.set(3, "physicoriumammobox", { turret_id = send_turret.ID })
end
local send_ms = send_total_ms / SEND_ITERS
TurretAmmoOrders.clear(3, { turret_id = send_turret.ID })

-- 8. Gunner decision (main-sub CrewAIOperate Before hook with fresh published pool, uncached each iteration).
gunner_turret.AddTag("ammowant:physicoriumammobox")
local GUNNER_ITERS = 200
local gunner_total_ms = 0
for _ = 1, GUNNER_ITERS do
    -- The clock stays within 2 s of published.completed_at; set (outside the timed region) resets the decision
    -- cache, so each timed call runs the full evaluate_turret.
    TurretAmmoOrders.set(1, "physicoriumammobox", { turret_id = gunner_turret.ID })
    local pt = {
        character = bot_alice,
        objective = {
            SubObjectives = { { _busy = true } }, -- non-empty so it evaluates decision without spawning move
            objectiveManager = bot_alice.AIController.ObjectiveManager,
            AddSubObjective = function() end,
        },
        PreventExecution = false,
    }
    local t0 = os.clock()
    crew_patch(gunner_comp, pt)
    gunner_total_ms = gunner_total_ms + (os.clock() - t0) * 1000
end
local gunner_ms = gunner_total_ms / GUNNER_ITERS

-- 9. The same gunner at 60 frames a second under one order (most frames stop at the 0.25 s interval).
local FRAME_SECONDS = 20
local frame_pt = {
    character = bot_alice,
    objective = {
        SubObjectives = { { _busy = true } },
        objectiveManager = bot_alice.AIController.ObjectiveManager,
        AddSubObjective = function() end,
    },
    PreventExecution = false,
}
local frames_t0 = os.clock()
for _ = 1, FRAME_SECONDS * 60 do
    clock = clock + 1 / 60
    crew_patch(gunner_comp, frame_pt)
end
local gunner_second_ms = (os.clock() - frames_t0) * 1000 / FRAME_SECONDS

-- 10. A refill gun (S1): the six-slot railgun loader holds the picked shell (satisfied). The full check runs
-- reorder.loader over Inventory.GetItemAt, with the decision cache reset outside the timed region like in 8.
local REFILL_ITERS = 200
local refill_total_ms = 0
for _ = 1, REFILL_ITERS do
    TurretAmmoOrders.set(14, "railgunshell", { turret_id = rail_turret.ID })
    local pt = {
        character = bot_alice,
        objective = {
            SubObjectives = { { _busy = true } },
            objectiveManager = bot_alice.AIController.ObjectiveManager,
            AddSubObjective = function() end,
        },
        PreventExecution = false,
    }
    local t0 = os.clock()
    crew_patch(rail_comp, pt)
    refill_total_ms = refill_total_ms + (os.clock() - t0) * 1000
end
local refill_ms = refill_total_ms / REFILL_ITERS

-- 11. The same satisfied refill gun at 60 frames a second under one order: between its 4 checks a second the loader is
-- watched, so the shell count is read every frame (S2). The count of reads proves the watch was armed.
local refill_frame_pt = {
    character = bot_alice,
    objective = {
        SubObjectives = { { _busy = true } },
        objectiveManager = bot_alice.AIController.ObjectiveManager,
        AddSubObjective = function() end,
    },
    PreventExecution = false,
}
shell_count_reads = 0
local refill_frames_t0 = os.clock()
for _ = 1, FRAME_SECONDS * 60 do
    clock = clock + 1 / 60
    crew_patch(rail_comp, refill_frame_pt)
end
local refill_second_ms = (os.clock() - refill_frames_t0) * 1000 / FRAME_SECONDS
local refill_count_reads = shell_count_reads
assert(refill_count_reads >= FRAME_SECONDS * 60 * 0.8, "the refill loader was not watched between checks")

-- 12. A satisfied single-slot gun at 60 frames a second (holds coilgunammobox, pick coilgunammobox): watched every
-- frame between its 4 checks a second just like a refill loader.
TurretAmmoOrders.set(1, "coilgunammobox", { turret_id = gunner_turret.ID })
local single_sat_pt = {
    character = bot_alice,
    objective = {
        SubObjectives = { { _busy = true } },
        objectiveManager = bot_alice.AIController.ObjectiveManager,
        AddSubObjective = function() end,
    },
    PreventExecution = false,
}
shell_count_reads = 0
local single_sat_t0 = os.clock()
for _ = 1, FRAME_SECONDS * 60 do
    clock = clock + 1 / 60
    crew_patch(gunner_comp, single_sat_pt)
end
local single_sat_second_ms = (os.clock() - single_sat_t0) * 1000 / FRAME_SECONDS
local single_sat_reads = shell_count_reads
assert(single_sat_reads >= FRAME_SECONDS * 60 * 0.8, "the satisfied single-slot loader was not watched between checks")

assert(select(2, TurretAmmoOrders.status_data()).mode == "active", "swap logic was disabled during the benchmark")

-- Close panel cleanly and print results.
toggle_hit = true
panel_think()
toggle_hit = false

print = real_print
print(string.format("Benchmark (3,800 items, 15 turrets, %d shown rows):", SHOWN_ROWS))
print(string.format("  idle think:                 %.4f ms", idle_ms))
print(string.format("  first scan (scan steps):    worst %.3f ms, total %.3f ms (%d steps)",
    first_scan_worst_ms, first_scan_total_ms, first_scan_steps))
print(string.format("  first scan (draw steps):    worst %.3f ms, total %.3f ms (%d steps)",
    first_draw_worst_ms, first_draw_total_ms, first_draw_steps))
print(string.format("  steady pass (scan steps):   worst %.3f ms, total %.3f ms (%d steps)",
    steady_scan_worst_ms, steady_scan_total_ms, steady_scan_steps))
print(string.format("  steady pass (draw steps):   worst %.3f ms, total %.3f ms (%d steps)",
    steady_draw_worst_ms, steady_draw_total_ms, steady_draw_steps))
print(string.format("  open panel with data:       worst %.3f ms, total %.3f ms (%d thinks)",
    open_worst_ms, open_total_ms, open_thinks))
print(string.format("  click showing Send (row 3): %.3f ms", click_show_send_ms))
print(string.format("  build one row:              %.3f ms", build_one_row_ms))
print(string.format("  in-place update all rows:   %.3f ms", inplace_all_rows_ms))
print(string.format("  Send:                       %.3f ms", send_ms))
print(string.format("  gunner decision:            %.4f ms", gunner_ms))
print(string.format("  one gunner, per second:     %.3f ms", gunner_second_ms))
print(string.format("  refill gunner decision:     %.4f ms", refill_ms))
print(string.format("  one refill gunner, per second: %.3f ms (%d shell count reads in %d s)",
    refill_second_ms, refill_count_reads, FRAME_SECONDS))
print(string.format("  one satisfied single-slot gunner, per second: %.3f ms (%d count reads in %d s)",
    single_sat_second_ms, single_sat_reads, FRAME_SECONDS))
