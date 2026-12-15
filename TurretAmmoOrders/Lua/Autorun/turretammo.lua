-- Turret Ammo Orders: bots swap a single-slot turret loader's ammo box to the prefab identifier
-- stored on the turret item as tag "ammowant:<identifier>" (Rule R1).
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

local VERSION = "0.1.0"
local PREFIX = "[TurretAmmoOrders] "
local TURRET_CLASS = "Barotrauma.Items.Components.Turret"
local MOVE_ITEM_CLASS = "Barotrauma.AIObjectiveMoveItem"
local OBJECTIVE_MANAGER_CLASS = "Barotrauma.AIObjectiveManager"
local CREW_AI_OPERATE_TYPES = { "System.Single", "Barotrauma.Character", "Barotrauma.AIObjectiveOperateItem" }
local TURRET_AMMO_SOURCE_TAG = "turretammosource"
local DEPTH_CHARGE_AMMO_SOURCE_TAG = "depthchargeammosource"
-- Standalone AIObjectiveMoveItem added via ObjectiveManager.AddObjective does not override GetPriority
-- (AIObjective.cs:405 uses BasePriority + CumulatedDevotion). A fresh order gets ManualPriority =
-- HighestManualOrderPriority -> priority 69 (AIObjectiveManager.cs:895), and CurrentOrder wins only
-- when strictly higher than the top objective (AIObjectiveManager.cs:257). 75 sits in 71-89: above
-- fresh orders (69) and below EmergencyObjectivePriority (90).
local SEND_BASE_PRIORITY = 75
local USAGE = "turretammo list | set <index> <identifier> | clear <index|all> | send <bot name> <turret index> | status"

local state = logic.new_state()
local error_times = {}
local patch_status = {}
local registration_failed = false
local disabled_for_round = false
local mod_clock = 0
local last_wall_time = nil
local last_poll_time = -1
local move_item_ctor = nil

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
    logic.record_event(state, t, kind, message)
end

local function read_objective_flags(obj)
    if obj == nil then
        return false, false
    end
    local completed = false
    local abandoned = false
    local ok_a, a = pcall(function() return obj.Abandon end)
    if ok_a and a == true then
        abandoned = true
    end
    if not abandoned then
        local ok_c, c = pcall(function() return obj.IsCompleted end)
        if ok_c and c == true then
            completed = true
        end
    end
    return completed, abandoned
end

local function release_pending_swap(turret_id, t, reason, apply_backoff, exclude_box)
    local entry = state.pending[turret_id]
    if entry == nil then
        return nil
    end
    local obj_completed, obj_abandoned = read_objective_flags(entry.objective)
    if entry.objective ~= nil and not obj_completed and not obj_abandoned then
        pcall(function()
            entry.objective.Abandon = true
        end)
    end
    logic.clear_pending_swap(state, turret_id)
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

local function item_identifier(item)
    if item == nil then
        return nil
    end
    local ok, id = pcall(function()
        if item.Prefab ~= nil and item.Prefab.Identifier ~= nil then
            return item.Prefab.Identifier
        end
        return nil
    end)
    if not ok or id == nil then
        return nil
    end
    return read_identifier_value(id)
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
            count = count + 1
            descriptors[count] = {
                identifier = item_identifier(contained),
                condition = cond,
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

local function collect_loader_ids(turrets)
    local loader_ids = {}
    for _, turret_item in ipairs(turrets) do
        if has_item_tag(turret_item, TURRET_AMMO_SOURCE_TAG)
            and get_component(turret_item, "ItemContainer") ~= nil then
            loader_ids[turret_item.ID] = true
        end
        local ok_links, links = pcall(function() return turret_item.linkedTo end)
        if ok_links and links ~= nil then
            for _, entity in ipairs(to_list(links)) do
                if entity ~= nil and entity.Removed ~= true
                    and get_component(entity, "ItemContainer") ~= nil then
                    loader_ids[entity.ID] = true
                end
            end
        end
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
            removed = false,
            same_submarine = is_same_submarine(item.Submarine, sub),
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
    character, box, objective_manager, loader_container, store_removed, base_priority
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
    obj.Equip = true
    obj.RemoveExistingWhenNecessary = true
    obj.RemoveExistingMax = 1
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
        -- Only a parent that was a live order when the swap began can be judged orphaned later.
        if entry.parent_was_live == true and is_parent_live(entry.parent_objective) == false then
            return false
        end
        return true
    elseif entry.via == "send" then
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

local function begin_swap(
    turret_item, loader_item, wanted, bot, box, via, move_obj, parent_objective, obj_mgr, t
)
    local turret_id = turret_item.ID
    local turret_name = item_display_name(turret_item)
    local bot_name = tostring(bot.Name or "bot")
    logic.start_pending_swap(state, turret_id, t, {
        turret_name = turret_name,
        wanted = wanted,
        bot_id = bot.ID,
        bot_name = bot_name,
        bot = bot,
        box_id = box.ID,
        via = via,
        objective = move_obj,
        parent_objective = parent_objective,
        objective_manager = obj_mgr,
        turret_item = turret_item,
        loader_item = loader_item,
    })
    if parent_objective ~= nil and state.pending[turret_id] ~= nil then
        state.pending[turret_id].parent_was_live = (is_parent_live(parent_objective) == true)
    end
    logic.invalidate_cache(state, turret_id)
    log_event(t, "start", string.format(
        "swap start: %s (#%s) -> %s (box #%s, bot %s, via %s)",
        turret_name, tostring(turret_id), wanted, tostring(box.ID), bot_name, via
    ))
end

local function poll_turret_pending(turret_id, t)
    local entry = state.pending[turret_id]
    if entry == nil then
        return "none"
    end
    local loader_has_wanted = false
    if entry.loader_item ~= nil and entry.loader_item.Removed ~= true then
        loader_has_wanted = logic.has_wanted_loaded(entry.wanted, read_contained_descriptors(entry.loader_item))
    end
    local obj_completed, obj_abandoned = read_objective_flags(entry.objective)
    local bot_alive = is_bot_alive(entry.bot)
    local attached = is_pending_attached(entry)
    local outcome = logic.classify_pending_swap(
        entry, t, loader_has_wanted, obj_completed, obj_abandoned, attached, bot_alive
    )
    if outcome == "completed" then
        logic.clear_pending_swap(state, turret_id)
        logic.invalidate_cache(state, turret_id)
        log_event(t, "completed", string.format(
            "swap completed: %s (#%s) loaded %s",
            tostring(entry.turret_name), tostring(turret_id), tostring(entry.wanted)
        ))
    elseif outcome == "completed_lost" then
        logic.clear_pending_swap(state, turret_id)
        logic.invalidate_cache(state, turret_id)
        log_event(t, "completed", string.format(
            "swap completed, box no longer loaded: %s (#%s) wanted %s",
            tostring(entry.turret_name), tostring(turret_id), tostring(entry.wanted)
        ))
    elseif outcome == "externally_satisfied" then
        release_pending_swap(turret_id, t, "loader already satisfied", false, false)
    elseif outcome == "interrupted" then
        release_pending_swap(turret_id, t, "interrupted", false, false)
    elseif outcome == "abandoned" then
        release_pending_swap(turret_id, t, "objective abandoned", true, true)
    elseif outcome == "timeout" then
        release_pending_swap(turret_id, t, string.format("timeout %d s", logic.SWAP_TIMEOUT), true, true)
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

local function evaluate_turret(turret_item, character, t)
    local turret_id = turret_item.ID
    local bot_id = character.ID
    local cached = logic.get_cached_decision(state, turret_id, bot_id, t)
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
    local wanted = get_wanted_ammo(turret_item)
    if wanted == nil then
        local decision = { needs = false, reason = "no_want" }
        logic.set_cached_decision(state, turret_id, bot_id, t, decision)
        return decision
    end
    local loader_item, loader_container = find_loader(turret_item, character)
    if loader_item == nil or loader_container == nil then
        local decision = { needs = false, reason = "no_loader", wanted = wanted }
        logic.set_cached_decision(state, turret_id, bot_id, t, decision)
        return decision
    end
    local contained = read_contained_descriptors(loader_item)
    local mismatched, reason = logic.is_loader_mismatched(wanted, loader_container.Capacity, contained)
    if not mismatched then
        local decision = { needs = false, reason = reason, wanted = wanted }
        logic.set_cached_decision(state, turret_id, bot_id, t, decision)
        return decision
    end
    local box, used_loader_ids = find_candidate_box(
        turret_item, loader_item, loader_container, wanted, character, nil, nil, t
    )
    local needed, swap_reason = logic.is_swap_needed(wanted, loader_container.Capacity, contained, box)
    local decision = {
        needs = needed,
        reason = swap_reason,
        wanted = wanted,
        box = box,
        loader_item = loader_item,
        loader_container = loader_container,
        loader_ids = used_loader_ids,
    }
    logic.set_cached_decision(state, turret_id, bot_id, t, decision)
    return decision
end

-- Behaviour 5: Before Turret.CrewAIOperate.
local function before_crew_ai_operate(instance, ptable)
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
    if logic.has_pending_swap(state, turret_id) then
        return
    end
    local t = now()
    if logic.is_backed_off(state, turret_id, t) then
        return
    end
    local decision = evaluate_turret(turret_item, character, t)
    if not decision.needs then
        return
    end
    if not is_collection_empty(objective.SubObjectives) then
        return
    end
    local loader_item = decision.loader_item
    local loader_container = decision.loader_container
    if loader_item == nil or loader_container == nil then
        loader_item, loader_container = find_loader(turret_item, character)
        if loader_item == nil or loader_container == nil then
            return
        end
    end
    local store_removed = logic.has_usable_item_to_store(read_contained_descriptors(loader_item))
    local ok_obj, move_obj = pcall(
        new_move_item_objective,
        character, decision.box, objective.objectiveManager, loader_container, store_removed, nil
    )
    if not ok_obj then
        logic.invalidate_cache(state, turret_id)
        logic.set_backoff(state, turret_id, t, logic.BACKOFF_SECONDS)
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
        "gunner", move_obj, objective, nil, t
    )
    -- Skip vanilla CrewAIOperate for this tick so the added ammo-swap sub-objective runs next.
    ptable.PreventExecution = true
    return false
end

local function on_think()
    if disabled_for_round or not is_ai_side() then
        return
    end
    local t = update_clock()
    if is_paused() then
        return
    end
    if next(state.pending) == nil then
        return
    end
    if last_poll_time >= 0 and t >= last_poll_time and (t - last_poll_time) < logic.CACHE_TTL then
        return
    end
    last_poll_time = t
    poll_all_pending(t)
end

local function reset_runtime_state()
    state = logic.new_state()
    error_times = {}
    last_poll_time = -1
    mod_clock = 0
    last_wall_time = nil
end

local function on_round_end()
    release_all_pending(now(), "round end")
    reset_runtime_state()
    if not registration_failed then
        disabled_for_round = false
    end
end

local function on_stop()
    release_all_pending(now(), "stop")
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

local function resolve_turret(index)
    local sub = get_main_sub()
    if sub == nil then
        log_line("no main submarine loaded")
        return nil
    end
    local turrets, sub_items = collect_sub_turrets(sub)
    local turret_item = turrets[index]
    if turret_item == nil then
        log_line("no turret at index " .. tostring(index) .. " (found " .. tostring(#turrets) .. ")")
        return nil
    end
    return turret_item, turrets, sub_items
end

local function cmd_list()
    local sub = get_main_sub()
    if sub == nil then
        log_line("no main submarine loaded")
        return
    end
    local turrets, sub_items = collect_sub_turrets(sub)
    if #turrets == 0 then
        log_line("no turrets found on main submarine")
        return
    end
    local loader_ids = collect_loader_ids(turrets)
    for index, turret_item in ipairs(turrets) do
        local loader_item, loader_container = find_loader(turret_item, nil)
        local loaded_id, loaded_cond = nil, nil
        local loader_name = nil
        local capacity = nil
        local aboard_text = "none"
        if loader_item ~= nil and loader_container ~= nil then
            loader_name = item_display_name(loader_item)
            capacity = loader_container.Capacity
            local contained = read_contained_descriptors(loader_item)
            local shown = logic.first_usable_item(contained) or contained[1]
            if shown ~= nil then
                loaded_id = shown.identifier
                loaded_cond = shown.condition
            end
            local matching_boxes = {}
            local m_count = 0
            for _, item in ipairs(sub_items) do
                if item ~= nil and item.Removed ~= true and is_same_submarine(item.Submarine, sub) then
                    local ok_c, cond = pcall(function() return item.Condition end)
                    if ok_c and type(cond) == "number" and cond > 0 and can_loader_contain(loader_container, item) then
                        m_count = m_count + 1
                        matching_boxes[m_count] = {
                            identifier = item_identifier(item),
                            condition = cond,
                            in_turret_loader = is_in_turret_loader(item, loader_ids),
                            removed = false,
                        }
                    end
                end
            end
            aboard_text = logic.count_ammo_aboard(matching_boxes)
        end
        log_line(logic.format_list_entry({
            index = index,
            turret_name = item_display_name(turret_item),
            loader_name = loader_name,
            capacity = capacity,
            loaded_id = loaded_id,
            loaded_condition = loaded_cond,
            wanted = get_wanted_ammo(turret_item),
            aboard_text = aboard_text,
        }))
    end
end

local function cmd_set(index, identifier)
    local turret_item, turrets = resolve_turret(index)
    if turret_item == nil then
        return
    end
    local loader_item, loader_container = find_loader(turret_item, nil)
    if loader_item == nil or loader_container == nil then
        log_line("turret [" .. tostring(index) .. "] " .. item_display_name(turret_item) .. " has no loader")
        return
    end
    local prefab = find_item_prefab(identifier)
    if prefab == nil then
        log_line("unknown item identifier: " .. identifier)
        return
    end
    if not can_loader_contain(loader_container, prefab) then
        log_line(identifier .. " is not accepted by " .. item_display_name(loader_item))
        return
    end
    for other_index, other_turret in ipairs(turrets) do
        if other_turret ~= turret_item and not is_same_entity(other_turret, turret_item) then
            local other_loader = find_loader(other_turret, nil)
            if other_loader ~= nil and is_same_entity(other_loader, loader_item) then
                local other_wanted = get_wanted_ammo(other_turret)
                if other_wanted ~= nil and other_wanted ~= identifier then
                    log_line(string.format(
                        "loader %s is shared with [%d] %s (wants %s); clear it or use the same type",
                        item_display_name(loader_item),
                        other_index,
                        item_display_name(other_turret),
                        other_wanted
                    ))
                    return
                end
            end
        end
    end
    local ok, prev, err = write_wanted_ammo(turret_item, identifier)
    if not ok then
        log_line("could not set wanted ammo: " .. tostring(err))
        return
    end
    local turret_id = turret_item.ID
    logic.invalidate_cache(state, turret_id)
    logic.clear_backoff(state, turret_id)
    logic.clear_box_exclusions(state, turret_id)
    if state.pending[turret_id] ~= nil and state.pending[turret_id].wanted ~= identifier then
        release_pending_swap(turret_id, now(), "set", false, false)
    end
    local note = (type(loader_container.Capacity) == "number" and loader_container.Capacity > 1)
        and " (multi-slot: not yet acted on in slice 1)" or ""
    local prev_note = prev ~= nil and (" (was " .. prev .. ")") or ""
    log_line(string.format(
        "set [%d] %s -> %s%s%s",
        index, item_display_name(turret_item), identifier, prev_note, note
    ))
end

local function cmd_clear(parsed)
    if parsed.all then
        local sub = get_main_sub()
        if sub == nil then
            log_line("no main submarine loaded")
            return
        end
        local turrets = collect_sub_turrets(sub)
        local cleared = 0
        local t = now()
        for _, turret_item in ipairs(turrets) do
            local ok, prev = write_wanted_ammo(turret_item, nil)
            if ok and prev ~= nil then
                cleared = cleared + 1
                local turret_id = turret_item.ID
                logic.invalidate_cache(state, turret_id)
                logic.clear_backoff(state, turret_id)
                logic.clear_box_exclusions(state, turret_id)
                release_pending_swap(turret_id, t, "clear all", false, false)
            end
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
        log_line("cleared wanted ammo on " .. tostring(cleared) .. " turret(s)")
        return
    end
    local turret_item = resolve_turret(parsed.index)
    if turret_item == nil then
        return
    end
    local ok, prev, err = write_wanted_ammo(turret_item, nil)
    if not ok then
        log_line("could not clear wanted ammo: " .. tostring(err))
        return
    end
    local turret_id = turret_item.ID
    logic.invalidate_cache(state, turret_id)
    logic.clear_backoff(state, turret_id)
    logic.clear_box_exclusions(state, turret_id)
    release_pending_swap(turret_id, now(), "clear", false, false)
    if prev == nil then
        log_line(string.format("turret [%d] %s had no wanted ammo", parsed.index, item_display_name(turret_item)))
    else
        log_line(string.format(
            "cleared [%d] %s (was %s)", parsed.index, item_display_name(turret_item), prev
        ))
    end
end

local function collect_player_bots()
    local bots = {}
    local count = 0
    if Character == nil or Character.CharacterList == nil then
        return bots
    end
    for _, ch in ipairs(to_list(Character.CharacterList)) do
        if ch ~= nil and ch.Removed ~= true and ch.IsDead ~= true
            and ch.IsBot == true and ch.IsOnPlayerTeam == true then
            count = count + 1
            bots[count] = {
                name = tostring(ch.Name or ""),
                character = ch,
            }
        end
    end
    return bots
end

-- Behaviour 6: turretammo send <bot name> <turret index>.
local function cmd_send(bot_query, index)
    if disabled_for_round then
        log_line("mod behaviour is disabled for this round")
        return
    end
    local turret_item, turrets, sub_items = resolve_turret(index)
    if turret_item == nil then
        return
    end
    local bots = collect_player_bots()
    local entry, match_reason = logic.resolve_bot_name(bot_query, bots)
    if entry == nil then
        log_line("bot '" .. bot_query .. "' " .. tostring(match_reason))
        return
    end
    local bot = entry.character
    local turret_id = turret_item.ID
    local t = now()
    if logic.has_pending_swap(state, turret_id) then
        local outcome = poll_turret_pending(turret_id, t)
        if outcome == "pending" then
            log_line("swap already pending for [" .. tostring(index) .. "] " .. item_display_name(turret_item))
            return
        end
    end
    while true do
        local other_pending = logic.find_pending_for_bot(state, bot.ID, entry.name, turret_id)
        if other_pending == nil then
            break
        end
        local outcome = poll_turret_pending(other_pending.turret_id, t)
        if outcome == "pending" then
            local other_label = tostring(other_pending.turret_name or "turret")
                .. " (#" .. tostring(other_pending.turret_id) .. ")"
            for i, t_item in ipairs(turrets) do
                if t_item.ID == other_pending.turret_id then
                    other_label = "[" .. tostring(i) .. "] "
                        .. tostring(other_pending.turret_name or item_display_name(t_item))
                    break
                end
            end
            log_line(entry.name .. " already has a swap pending for " .. other_label)
            return
        end
    end
    local backed_off, remaining = logic.is_backed_off(state, turret_id, t)
    if backed_off then
        log_line(string.format(
            "turret [%d] %s is backed off (%.0fs left)",
            index, item_display_name(turret_item), remaining
        ))
        return
    end
    local wanted = get_wanted_ammo(turret_item)
    if wanted == nil then
        log_line("turret [" .. tostring(index) .. "] has no wanted ammo; run turretammo set first")
        return
    end
    local loader_item, loader_container = find_loader(turret_item, bot)
    if loader_item == nil or loader_container == nil then
        log_line("turret [" .. tostring(index) .. "] has no loader")
        return
    end
    local contained = read_contained_descriptors(loader_item)
    local mismatched, reason = logic.is_loader_mismatched(wanted, loader_container.Capacity, contained)
    if not mismatched then
        log_line("no swap needed for [" .. tostring(index) .. "] (" .. tostring(reason) .. ")")
        return
    end
    local loader_ids = collect_loader_ids(turrets)
    local box = find_candidate_box(turret_item, loader_item, loader_container, wanted, bot, sub_items, loader_ids, t)
    if box == nil then
        log_line("no usable " .. wanted .. " box aboard for " .. entry.name)
        return
    end
    local ok_mgr, obj_mgr = pcall(function()
        return bot.AIController ~= nil and bot.AIController.ObjectiveManager or nil
    end)
    if not ok_mgr or obj_mgr == nil then
        log_line("could not read ObjectiveManager for " .. entry.name)
        return
    end
    if has_foreign_top_level_move_item(obj_mgr) then
        log_line(entry.name .. " already has another MoveItem objective active")
        return
    end
    local store_removed = logic.has_usable_item_to_store(contained)
    local ok_obj, move_obj = pcall(
        new_move_item_objective, bot, box, obj_mgr, loader_container, store_removed, SEND_BASE_PRIORITY
    )
    if not ok_obj then
        log_line("could not build swap objective: " .. tostring(move_obj))
        return
    end
    local ok_add, add_err = pcall(function()
        obj_mgr.AddObjective(move_obj)
    end)
    if not ok_add then
        log_line("could not add objective to " .. entry.name .. ": " .. tostring(add_err))
        return
    end
    begin_swap(turret_item, loader_item, wanted, bot, box, "send", move_obj, nil, obj_mgr, t)
end

local function cmd_status()
    local t = now()
    if not is_paused() then
        poll_all_pending(t)
    end
    local mode = disabled_for_round and "disabled" or "active"
    log_line("status: v" .. VERSION .. " (" .. mode .. ")")

    local p_keys = {}
    local p_count = 0
    for name in pairs(patch_status) do
        p_count = p_count + 1
        p_keys[p_count] = name
    end
    table.sort(p_keys)
    local p_parts = {}
    for i = 1, p_count do
        p_parts[i] = p_keys[i] .. "=" .. tostring(patch_status[p_keys[i]])
    end
    log_line("patches: " .. (p_count > 0 and table.concat(p_parts, ", ") or "none"))

    local pend_parts = {}
    local pend_count = 0
    for turret_id, entry in pairs(state.pending) do
        pend_count = pend_count + 1
        pend_parts[pend_count] = string.format(
            "#%s %s -> %s (bot %s, %.0fs)",
            tostring(turret_id), tostring(entry.turret_name), tostring(entry.wanted),
            tostring(entry.bot_name), math.max(0, t - entry.started_at)
        )
    end
    table.sort(pend_parts)
    log_line("pending swaps: " .. (pend_count > 0 and table.concat(pend_parts, "; ") or "none"))

    local bo_keys = {}
    local bo_key_count = 0
    for turret_id in pairs(state.backoffs) do
        bo_key_count = bo_key_count + 1
        bo_keys[bo_key_count] = turret_id
    end
    local bo_parts = {}
    local bo_count = 0
    for i = 1, bo_key_count do
        local turret_id = bo_keys[i]
        local active, remaining = logic.is_backed_off(state, turret_id, t)
        if active then
            bo_count = bo_count + 1
            bo_parts[bo_count] = string.format("#%s (%.0fs left)", tostring(turret_id), remaining)
        end
    end
    table.sort(bo_parts)
    log_line("back-offs: " .. (bo_count > 0 and table.concat(bo_parts, ", ") or "none"))

    if #state.events == 0 then
        log_line("events: none")
    else
        log_line("events (last " .. tostring(#state.events) .. "):")
        for _, ev in ipairs(state.events) do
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

-- Registrations: a failure logs one line, switches behaviour off for the round and leaves vanilla behaviour.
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
        name = "think",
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
    local ok, err = pcall(reg.register)
    if not ok then
        patch_status[reg.name] = "FAILED: " .. tostring(err)
        registration_failed = true
        disabled_for_round = true
        log_line("could not register " .. reg.name .. ": " .. tostring(err) .. "; mod is off")
        return
    end
    patch_status[reg.name] = "on"
end

log_line("loaded (v" .. VERSION .. ")")
