-- Leonida Connect: the keeper (`scripts/lib/lc_keeper.luau`)
--
-- One character who stands in the base and looks after the stash. He appears
-- when the player comes near the base and is removed when the player leaves or
-- the base changes. The game's own interaction prompt sits on him ("STASH").
-- Built on VISE's npc_director (spawning) and prompt_helpers (the prompt).
--
--   local Keeper = require("lc_keeper")(vise, log)
--   Keeper.tick(dt)                     every tick: runs the spawn, true once per press
--   Keeper.update(place or nil, x, y, spot)   now and then: where the base is, where the player
--       is, and the spot the player chose for him ({ x, y, z, heading, exact }) if any
--   Keeper.remove()

return function(vise, log)
    local Keeper = {}

    -- Models tried in turn until one appears. Civilians first: a gang hideout
    -- character keeps the game's detection marker over his head, whatever side he
    -- is on. Then the hideout character that is known to load, then the ambient
    -- model VISE ships verified, then the two protagonists.
    local MODELS = {
        "a_m_x_kl_genshopkeeper_00",
        "s_m_x_aa_shopkeeperbodega_00",
        "cmp_safeh_m_00",
        "cmp_drghs_m_01",
        "g_m_m_cmp_drgkp_grd_00",
        "a_m_y_skater_01",
        "player_story000_01",
        "0x6B13B6B43F959856", -- player_story000_00
    }
    local TIMEOUT_MS = 8000 -- for the model to load, then for the character to arrive
    local APPEAR, LEAVE = 70, 160 -- metres from the base
    local OFFSET = 1.5 -- metres from the point of the place
    local RETRY = 1 -- seconds after a failed spawn, before the next model

    local okD, Npc = pcall(require, "npc_director")
    local okP, Prompt = pcall(require, "prompt_helpers")
    if not okD then
        log("npc_director missing, no keeper. " .. tostring(Npc))
    end
    if not okP then
        log("prompt_helpers missing, no keeper prompt. " .. tostring(Prompt))
    end
    local cast = if okD then Npc.Director.new({ auto_cleanup_on_unload = true, default_cleanup_mode = "delete" }) else nil

    local place = nil -- the place the keeper stands at
    local stood = nil -- the spot he was put at
    local ped = nil :: string?
    local pending = false
    local prompt = nil :: number?
    local wait = 0 -- seconds before the next spawn or prompt try
    local try = 1 -- which model is tried next
    local said = {}

    local function once(text)
        if not said[text] then
            said[text] = true
            log(text)
        end
    end

    -- Puts the keeper on the player's side: same relationship group, nothing to do.
    local function befriend(handle)
        local okP, player = pcall(vise.native.call, "PLAYER::PLAYER_PED_ID", "->h")
        if not okP or type(player) ~= "string" then
            return false
        end
        local okG, group = pcall(vise.native.call, "PED::GET_PED_RELATIONSHIP_GROUP_HASH", "h->u32", player)
        if not okG or type(group) ~= "number" or group == 0 then
            return false
        end
        local ok = pcall(vise.native.call, "PED::SET_PED_RELATIONSHIP_GROUP_HASH", "h,u32->", handle, group)
        return ok, group
    end

    local function exists(handle)
        local ok, yes = pcall(vise.native.call, "ENTITY::DOES_ENTITY_EXIST", "h->b", handle)
        return ok and yes == true
    end

    function Keeper.remove()
        if prompt ~= nil and okP then
            pcall(Prompt.remove, prompt)
        end
        prompt = nil
        if ped ~= nil and cast ~= nil then
            pcall(cast.delete, cast, ped)
            log("keeper removed")
        end
        ped = nil
        place = nil
    end

    function Keeper.present()
        return ped ~= nil
    end

    function Keeper.update(base, x, y, chosen)
        if cast == nil then
            return
        end
        local d = if base and x then math.sqrt((base.x - x) ^ 2 + (base.y - y) ^ 2) else nil
        local wanted = if base then (chosen or base.keeper) else nil
        if place ~= nil and (base ~= place or d == nil or d > LEAVE or (ped ~= nil and wanted ~= stood)) then
            Keeper.remove()
        end
        if ped ~= nil and not exists(ped) then
            log("keeper is gone, he will come back")
            ped, prompt = nil, nil
        end
        if base == nil or d == nil or d > APPEAR or pending or wait > 0 then
            return
        end
        if ped == nil then
            pending = true
            place = base
            local at = base
            local model = MODELS[try]
            local spot = wanted
            local sx = if spot then spot.x else at.x + OFFSET
            local sy = if spot then spot.y else at.y + OFFSET
            local sz = if spot and spot.z then spot.z else at.z
            local hash = Npc.resolve_model_hash(model)
            local okV, valid = false, nil
            if hash ~= nil then
                okV, valid = pcall(vise.native.call, "STREAMING::IS_MODEL_VALID", "u64->b", hash)
            end
            log(string.format("keeper try / %s / hash %s / valid %s / at %.1f %.1f %.1f", model, tostring(hash),
                if okV then tostring(valid) else "unknown", sx, sy, sz))
            if hash == nil or (okV and valid == false) then
                pending = false
                try = try % #MODELS + 1
                wait = 0.5
                return
            end
            cast:spawn_async({
                model = model,
                x = sx, y = sy, z = sz,
                timeout_ms = TIMEOUT_MS,
                heading = 0,
                snap_ground = not (spot and spot.exact),
                invincible = true,
                block_non_temp_events = true,
                mission_entity = true,
                behavior = "none",
                tag = "keeper",
            }, function(spawned, err)
                pending = false
                if spawned ~= nil and place == at then
                    ped = spawned
                    stood = spot
                    if spot and spot.exact then
                        -- the spot the player chose: exactly there, facing the way the player faced
                        pcall(vise.native.call, "ENTITY::SET_ENTITY_COORDS", "h,v3,b,b,b,f32->", spawned, spot.x, spot.y, spot.z, false, false, false, 0.0)
                        if spot.heading then
                            pcall(vise.native.call, "ENTITY::SET_ENTITY_HEADING", "h,f32->", spawned, spot.heading)
                        end
                    end
                    local friend, group = befriend(spawned)
                    pcall(Npc.clear_tasks, spawned, true)
                    log(string.format("keeper in place / %s / %s / friendly %s / group %s", at.name, model, tostring(friend),
                        if type(group) == "number" then string.format("0x%08X", group) else "unknown"))
                elseif spawned ~= nil then
                    pcall(cast.delete, cast, spawned) -- the base changed meanwhile
                else
                    wait = RETRY
                    try = try % #MODELS + 1
                    log("keeper did not appear / " .. model .. " / " .. tostring(err))
                end
            end)
        elseif ped ~= nil and okP and (prompt == nil or not Prompt.exists(prompt)) then
            befriend(ped)
            local id, err = Prompt.on(ped, "STASH")
            prompt = id
            if id == nil then
                wait = 2
                once("keeper prompt failed / " .. tostring(err))
            end
        end
    end

    -- Every tick. True once each time the player presses the keeper's prompt.
    function Keeper.tick(dt)
        if cast == nil then
            return false
        end
        if wait > 0 then
            wait -= dt
        end
        cast:tick(dt)
        if prompt ~= nil and okP then
            return Prompt.pressed(prompt)
        end
        return false
    end

    -- What the player carries, as far as the game says (read only). For the log:
    -- it tells how the game holds a looted bag, before anything tries to take one.
    -- The entities attached to the player are listed the way the Perpetuity mod
    -- lists nearby characters (an item set), then described one by one.
    function Keeper.carried()
        local call = vise.native.call
        local okPed, player = pcall(call, "PLAYER::PLAYER_PED_ID", "->h")
        if not okPed or type(player) ~= "string" then
            return "player unknown"
        end
        local out = {}
        local okA, any = pcall(call, "PED::_GET_PED_HAS_ANY_CARRIED_ENTITY", "h,b,b->b", player, true, false)
        table.insert(out, "carried any " .. (if okA then tostring(any) else "unreadable"))
        local okI, inventory = pcall(call, "INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_PED", "h->i32", player)
        table.insert(out, "player inventory " .. (if okI then tostring(inventory) else "unreadable"))

        local okS, set = pcall(call, "ITEMSETS::CREATE_ITEMSET", "b->i32", true)
        if not okS or type(set) ~= "number" then
            table.insert(out, "no item set")
            return table.concat(out, " / ")
        end
        local okList, why = pcall(function()
            call("PED::FIND_ALL_ATTACHED_CARRIABLE_ENTITIES", "h,i32->", player, set)
            local size = call("ITEMSETS::GET_ITEMSET_SIZE", "i32->i32", set)
            table.insert(out, "attached " .. tostring(size))
            if type(size) ~= "number" then
                return
            end
            for i = 0, math.min(size, 6) - 1 do
                local item = call("ITEMSETS::GET_INDEXED_ITEM_IN_ITEMSET", "i32,i32->i32", i, set)
                local okO, object = pcall(call, "MISC::_GET_OBJECT_FROM_INDEXED_ITEM", "i32->h", item)
                if okO and type(object) == "string" and exists(object) then
                    local okM, model = pcall(call, "ENTITY::GET_ENTITY_MODEL", "h->u64", object)
                    local okT, kind = pcall(call, "ENTITY::_GET_CARRIABLE_ENTITY_CARRY_TYPE", "h->i32", object)
                    local okV, inv = pcall(call, "INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_OBJECT", "h->i32", object)
                    table.insert(out, string.format("[%d] model %s type %s inventory %s", i, if okM then tostring(model) else "?",
                        if okT then tostring(kind) else "?", if okV then tostring(inv) else "?"))
                else
                    table.insert(out, string.format("[%d] item %s is not an object", i, tostring(item)))
                end
            end
        end)
        if not okList then
            table.insert(out, "list failed " .. tostring(why))
        end
        pcall(call, "ITEMSETS::DESTROY_ITEMSET", "i32->", set)
        return table.concat(out, " / ")
    end

    return Keeper
end
