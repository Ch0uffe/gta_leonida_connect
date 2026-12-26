-- Leonida Connect: the sellers (`scripts/lib/lc_seller.luau`)
--
-- A seller stands at his spot on the map and sells some drugs for cash. He has
-- a marker on the map. He appears when the player comes near (the game has no
-- characters far from the player), on the walkable ground nearest to his spot,
-- with the game's own prompt on him ("BUY"). The list of sellers is in
-- lc_data.luau.
--
--   local Seller = require("lc_seller")(vise, log, Data)
--   Seller.tick(dt, x, y, z) -> the seller whose prompt was pressed, or nil
--   Seller.near() -> the seller who is there now, or nil

return function(vise, log, Data)
    local Seller = {}

    local NEAR, LEAVE = 150, 400 -- metres: he appears, he is put away again
    local SNAP = 25.0 -- metres: how far from his spot the walkable ground may be
    local okD, Npc = pcall(require, "npc_director")
    local okP, Prompt = pcall(require, "prompt_helpers")
    local okN, Nav = pcall(require, "world_nav")
    if not okD then
        log("npc_director missing, no sellers. " .. tostring(Npc))
    end
    local cast = if okD then Npc.Director.new({ auto_cleanup_on_unload = true, default_cleanup_mode = "delete" }) else nil

    local function joaat(text)
        local h = 0
        for i = 1, #text do
            h = bit32.band(h + string.byte(string.lower(text), i), 0xFFFFFFFF)
            h = bit32.band(h + bit32.lshift(h, 10), 0xFFFFFFFF)
            h = bit32.bxor(h, bit32.rshift(h, 6))
        end
        h = bit32.band(h + bit32.lshift(h, 3), 0xFFFFFFFF)
        h = bit32.bxor(h, bit32.rshift(h, 11))
        return bit32.band(h + bit32.lshift(h, 15), 0xFFFFFFFF)
    end

    -- One record per seller: where he really stands, his character, his prompt.
    local live = {}
    for _, s in ipairs(Data.sellers or {}) do
        live[s.id] = { seller = s, x = s.x, y = s.y, z = s.z or 0, exact = false, tries = 0, try = 1, wait = 0, pending = false }
    end
    local think = 0

    local function unmark()
        for _, r in pairs(live) do
            if r.blip ~= nil then
                local b = buffer.create(4)
                buffer.writei32(b, 0, r.blip)
                pcall(vise.native.call, "MAP::REMOVE_BLIP", "buf->", b)
                r.blip = nil
            end
        end
    end

    local function unmark_one(r)
        if r.blip ~= nil then
            local b = buffer.create(4)
            buffer.writei32(b, 0, r.blip)
            pcall(vise.native.call, "MAP::REMOVE_BLIP", "buf->", b)
            r.blip = nil
        end
    end

    -- The marker's name on the map. Without it the game shows the name of the
    -- marker's style ("Friend"). VISE hands out a text key for the words
    -- (vise.gameui.text_key); the key is kept, so each name is asked once.
    local nameKeys = {}
    local function name_marker(id, words)
        local g = (vise :: any).gameui
        if type(g) ~= "table" or type(g.text_key) ~= "function" then
            return false
        end
        local key = nameKeys[words]
        if key == nil then
            local ok, h = pcall(g.text_key, words)
            key = ok and type(h) == "number" and h > 0 and h < 4294967296 and h or false
            nameKeys[words] = key
        end
        if not key then
            return false
        end
        if pcall(vise.native.call, "MAP::_BLIP_SET_TEXT_BY_HASH", "i32,u32->", id, key) then
            return true
        end
        local _, text = pcall(vise.native.call, "HUD::_CREATE_LOCALIZED_TEXT", "i32,u32,u64->u64", 0, key, 0)
        if type(text) == "number" and text ~= 0 or type(text) == "string" and tonumber(text) ~= 0 then
            return (pcall(vise.native.call, "MAP::_BLIP_SET_TEXT", "i32,u64->", id, text))
        end
        return false
    end
    local function mark(r)
        if r.blip ~= nil then
            local b = buffer.create(4)
            buffer.writei32(b, 0, r.blip)
            pcall(vise.native.call, "MAP::REMOVE_BLIP", "buf->", b)
            r.blip = nil
        end
        local named = false
        local ok, id = pcall(vise.native.call, "MAP::BLIP_ADD_FOR_COORDS", "u32,v3->i32", joaat("blip_style_friendly"), r.x, r.y, r.z)
        if ok and type(id) == "number" and id ~= 0 then
            r.blip = id
            pcall(vise.native.call, "MAP::SET_BLIP_SPRITE", "i32,u32,b->", id, joaat("blip_location_drugs"), true)
            named = name_marker(id, r.seller.name)
        end
        log(string.format("seller marker / %s / %.0f %.0f / %s / name %s", r.seller.name, r.x, r.y, if r.blip then "on the map" else "refused by the game", if named then "set" else "not set"))
    end

    local function exists(handle)
        local ok, yes = pcall(vise.native.call, "ENTITY::DOES_ENTITY_EXIST", "h->b", handle)
        if not (ok and yes == true) then
            return false
        end
        local okDead, dead = pcall(vise.native.call, "ENTITY::IS_ENTITY_DEAD", "h->b", handle)
        return not (okDead and dead == true)
    end

    local function put_away(r)
        if r.prompt ~= nil and okP then
            pcall(Prompt.remove, r.prompt)
        end
        r.prompt = nil
        if r.ped ~= nil and cast ~= nil then
            pcall(cast.delete, cast, r.ped)
        end
        r.ped = nil
    end

    local function place(r, pz)
        if not r.exact then
            local ok, x, y, z = pcall(vise.native.call, "PATH::_FIND_CLOSEST_NAVMESH_POINT", "v3,f32,i32->v3", r.x, r.y, pz, SNAP, 3)
            if ok and type(x) == "number" and type(y) == "number" and type(z) == "number" and x == x and not (x == 0 and y == 0) then
                r.x, r.y, r.z, r.exact = x, y, z, true
                mark(r)
                log(string.format("seller spot / %s / walkable ground at %.1f %.1f %.1f", r.seller.name, x, y, z))
            else
                r.tries += 1
                if r.tries < 4 then
                    r.wait = 1
                    return
                end
                local gz = pz
                if okN and Nav.resolve_ground_z ~= nil then
                    local okG, g, hit = pcall(Nav.resolve_ground_z, r.x, r.y, pz + 30, pz)
                    if okG and type(g) == "number" and hit == true then
                        gz = g
                    end
                end
                r.z, r.exact = gz, true
                log(string.format("seller spot / %s / no walkable ground found, kept %.1f %.1f %.1f", r.seller.name, r.x, r.y, gz))
            end
        end
        local models = r.seller.models
        local model = models[r.try]
        local hash = Npc.resolve_model_hash(model)
        local okV, valid = false, nil
        if hash ~= nil then
            okV, valid = pcall(vise.native.call, "STREAMING::IS_MODEL_VALID", "u64->b", hash)
        end
        if hash == nil or (okV and valid == false) then
            log("seller model unknown to the game / " .. model)
            r.try = r.try % #models + 1
            r.wait = 0.5
            return
        end
        r.pending = true
        cast:spawn_async({
            model = model,
            x = r.x, y = r.y, z = r.z,
            timeout_ms = 8000,
            heading = 0,
            snap_ground = true,
            invincible = true,
            block_non_temp_events = true,
            mission_entity = true,
            behavior = "none",
            tag = "seller",
        }, function(spawned, err)
            r.pending = false
            if spawned ~= nil then
                r.ped = spawned
                pcall(Npc.clear_tasks, spawned, true)
                log(string.format("seller in place / %s / %s / %.1f %.1f %.1f", r.seller.name, model, r.x, r.y, r.z))
            else
                r.wait = 1
                r.try = r.try % #models + 1
                log("seller did not appear / " .. model .. " / " .. tostring(err))
            end
        end)
    end

    function Seller.near()
        for _, r in pairs(live) do
            if r.ped ~= nil then
                return r.seller
            end
        end
        return nil
    end

    -- `open(id)`: whether the player has unlocked that seller. A locked one has
    -- no marker and does not appear.
    function Seller.tick(dt, x, y, z, open)
        if cast == nil then
            return nil
        end
        cast:tick(dt)
        for _, r in pairs(live) do
            local on = open == nil or open(r.seller.id) == true
            if on and not r.marked then
                r.marked = true
                mark(r)
            elseif not on and r.marked then
                r.marked = false
                put_away(r)
                unmark_one(r)
            end
        end
        think -= dt
        local now = think <= 0 and x ~= nil
        if now then
            think = 0.5
        end
        local pressed = nil
        for _, r in pairs(live) do
            if r.wait > 0 then
                r.wait -= dt
            end
            if now then
                local d = math.sqrt((r.x - x) ^ 2 + (r.y - y) ^ 2)
                if not r.marked then
                    -- locked: nothing of him in the world
                elseif r.ped ~= nil and not exists(r.ped) then
                    log("seller is gone, he will come back / " .. r.seller.name)
                    put_away(r)
                    r.wait = 5
                elseif r.ped ~= nil and d > LEAVE then
                    put_away(r)
                elseif r.ped == nil and not r.pending and r.wait <= 0 and d <= NEAR then
                    place(r, z or r.z)
                elseif r.ped ~= nil and okP and (r.prompt == nil or not Prompt.exists(r.prompt)) then
                    local id, err = Prompt.on(r.ped, "BUY")
                    r.prompt = id
                    if id == nil then
                        r.wait = 2
                        log("seller prompt failed / " .. tostring(err))
                    end
                end
            end
            if r.prompt ~= nil and okP and Prompt.pressed(r.prompt) then
                pressed = r.seller
            end
        end
        return pressed
    end

    if vise.on_unload ~= nil then
        pcall(vise.on_unload, unmark)
    end

    return Seller
end
