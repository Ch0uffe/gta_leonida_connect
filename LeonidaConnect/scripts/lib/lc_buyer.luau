-- Leonida Connect: the buyer (`scripts/lib/lc_buyer.luau`)
--
-- "Find buyer" makes a deal: someone 1 to 8 km from the player who takes one
-- drug the player carries, for cash. The spot gets a marker on the map. The
-- buyer himself only appears once the player is close, because the game has
-- no ground and no characters that far from the player: the spot is first
-- chosen on the map (on land, by the outline of the coast), then put on real
-- walkable ground when the player arrives. The game's own prompt sits on him
-- ("SELL COCAINE").
--
-- Prices are per unit and are in lc_data.luau: 20 % above the best price
-- the game's own fences give.
--
--   local Buyer = require("lc_buyer")(vise, log, Data)
--   Buyer.price(drug, qty) -> dollars
--   Buyer.quote(drug, carried, room) -> qty, dollars   (the most that fits in `room` dollars)
--   Buyer.find(drug, qty, dollars, x, y, z) -> deal, or nil and why
--   Buyer.deal() -> { drug, qty, price, x, y, z } or nil
--   Buyer.tick(dt, x, y, z) -> true once per press of the buyer's prompt
--   Buyer.finish()     the sale is done: he walks off
--   Buyer.cancel()     no deal any more

return function(vise, log, Data)
    local Buyer = {}

    local MIN, MAX = 1000, 8000 -- metres from the player to the buyer
    local NEAR, LEAVE = 150, 400 -- metres: he appears, he is put away again
    local EDGE = 120 -- metres of land wanted around the spot
    local CLEAR = 250 -- metres kept from the gangs' places
    -- Characters tried in turn until one appears: customers of Vice Hustling
    -- (64-bit model keys), then the ones the keeper is known to load.
    local MODELS = {
        "0x13BB5F7616899F6D", "0x2A183FEB65E84A8C", "0x6F4A92E77592F563", "0x09BA59DF13C72376",
        "0x9A3A5AAAEE35D3E4", "0xCB497456903293DE",
        "a_m_x_kl_genshopkeeper_00", "cmp_safeh_m_00", "a_m_y_skater_01",
    }

    local okD, Npc = pcall(require, "npc_director")
    local okP, Prompt = pcall(require, "prompt_helpers")
    local okN, Nav = pcall(require, "world_nav")
    local okS, Spots = pcall(require, "lc_spots")
    if not okS then
        log("lc_spots missing: buyers wait anywhere on land. " .. tostring(Spots))
    end
    if not okD then
        log("npc_director missing, no buyer. " .. tostring(Npc))
    end
    local cast = if okD then Npc.Director.new({ auto_cleanup_on_unload = true, default_cleanup_mode = "delete" }) else nil

    -- Prices ------------------------------------------------------------------
    local bonus = 0
    function Buyer.price(drug, qty)
        if type(drug.price) ~= "number" or qty < 1 then
            return 0
        end
        return math.floor(drug.price * qty * (1 + bonus) + 0.5)
    end

    -- What the player's level adds to every price (0.06 for 6 %).
    function Buyer.set_bonus(share)
        bonus = if type(share) == "number" and share > 0 then share else 0
    end

    -- The most of what is carried whose price fits in `room` dollars.
    function Buyer.quote(drug, carried, room)
        if carried < 1 or Buyer.price(drug, 1) > room then
            return 0, 0
        end
        local lo, hi = 1, carried
        while lo < hi do
            local mid = math.ceil((lo + hi) / 2)
            if Buyer.price(drug, mid) <= room then
                lo = mid
            else
                hi = mid - 1
            end
        end
        return lo, Buyer.price(drug, lo)
    end

    -- The map --------------------------------------------------------------------
    -- Land or water, by the outline of the coast (lakes are loops inside it).
    local function land(x, y)
        local inside = false
        for _, loop in ipairs(Data.coast) do
            local n = #loop / 2
            local jx, jy = loop[n * 2 - 1], loop[n * 2]
            for i = 1, n do
                local ix, iy = loop[i * 2 - 1], loop[i * 2]
                if (iy > y) ~= (jy > y) and x < (jx - ix) * (y - iy) / (jy - iy) + ix then
                    inside = not inside
                end
                jx, jy = ix, iy
            end
        end
        return inside
    end
    Buyer.land = land

    local function good_spot(x, y)
        if not land(x, y) then
            return false
        end
        for k = 0, 3 do
            local a = k * math.pi / 2
            if not land(x + math.sin(a) * EDGE, y + math.cos(a) * EDGE) then
                return false
            end
        end
        for _, p in ipairs(Data.places) do
            if (p.x - x) ^ 2 + (p.y - y) ^ 2 < CLEAR * CLEAR then
                return false
            end
        end
        return true
    end

    -- The game's hash of a name (for its map markers).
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
    Buyer.joaat = joaat

    local deal = nil
    local blip = nil :: number?
    local ped = nil :: string?
    local prompt = nil :: number?
    local pending = false
    local wait, think = 0, 0
    local try = 1
    local leaving = {} -- buyers who were paid: { ped, left }

    local function unmark()
        if blip ~= nil then
            local b = buffer.create(4)
            buffer.writei32(b, 0, blip)
            pcall(vise.native.call, "MAP::REMOVE_BLIP", "buf->", b)
            blip = nil
        end
    end

    local function mark(x, y, z)
        unmark()
        local ok, id = pcall(vise.native.call, "MAP::BLIP_ADD_FOR_COORDS", "u32,v3->i32", joaat("blip_style_objective"), x, y, z)
        if ok and type(id) == "number" and id ~= 0 then
            blip = id
            pcall(vise.native.call, "MAP::SET_BLIP_SPRITE", "i32,u32,b->", id, joaat("blip_ambient_cash"), true)
            return true
        end
        return false
    end

    local function exists(handle)
        local ok, yes = pcall(vise.native.call, "ENTITY::DOES_ENTITY_EXIST", "h->b", handle)
        if not (ok and yes == true) then
            return false
        end
        local okDead, dead = pcall(vise.native.call, "ENTITY::IS_ENTITY_DEAD", "h->b", handle)
        return not (okDead and dead == true)
    end

    local function put_away()
        if prompt ~= nil and okP then
            pcall(Prompt.remove, prompt)
        end
        prompt = nil
        if ped ~= nil and cast ~= nil then
            pcall(cast.delete, cast, ped)
        end
        ped = nil
    end

    function Buyer.deal()
        return deal
    end

    function Buyer.present()
        return ped ~= nil
    end

    local function clear_of_gangs(x, y)
        for _, p in ipairs(Data.places) do
            if (p.x - x) ^ 2 + (p.y - y) ^ 2 < CLEAR * CLEAR then
                return false
            end
        end
        return true
    end

    -- Where a buyer waits: next to a shop, a bar, a home (lc_spots) 1 to 8 km
    -- from x, y, so that he is in a town; away from the gangs' places. Only
    -- when no such place is in reach: anywhere on dry land.
    function Buyer.spot(x, y, from, to)
        local MIN, MAX = from or MIN, to or MAX
        if okS and type(Spots) == "table" then
            local near = {}
            for i = 1, #Spots - 1, 2 do
                local d2 = (Spots[i] - x) ^ 2 + (Spots[i + 1] - y) ^ 2
                if d2 >= MIN * MIN and d2 <= MAX * MAX then
                    table.insert(near, i)
                end
            end
            for _ = 1, math.min(40, #near) do
                local i = near[math.random(#near)]
                -- a few steps from the door, not inside the building
                local angle = math.random() * 2 * math.pi
                local step = 10 + math.random() * 15
                local bx, by = Spots[i] + math.sin(angle) * step, Spots[i + 1] + math.cos(angle) * step
                if land(bx, by) and clear_of_gangs(bx, by) then
                    return bx, by, true
                end
            end
        end
        for _ = 1, 120 do
            local angle = math.random() * 2 * math.pi
            local far = MIN + math.random() * (MAX - MIN)
            local bx, by = x + math.sin(angle) * far, y + math.cos(angle) * far
            if good_spot(bx, by) then
                return bx, by, false
            end
        end
        return nil
    end

    -- A deal with a buyer who waits at bx, by. `extra`: who he is, the order he came from.
    -- Markers for the orders the player marked, one each: { [order id] = blip }.
    -- The deal under way uses the marker of its order (extra.pinned) and makes none.
    local pins = {}
    function Buyer.unpin(id)
        if pins[id] ~= nil then
            local b = buffer.create(4)
            buffer.writei32(b, 0, pins[id])
            pcall(vise.native.call, "MAP::REMOVE_BLIP", "buf->", b)
            pins[id] = nil
        end
    end
    function Buyer.pin(id, x, y, z)
        if pins[id] ~= nil then
            return true
        end
        local ok, b = pcall(vise.native.call, "MAP::BLIP_ADD_FOR_COORDS", "u32,v3->i32", joaat("blip_style_objective"), x, y, z)
        if ok and type(b) == "number" and b ~= 0 then
            pins[id] = b
            pcall(vise.native.call, "MAP::SET_BLIP_SPRITE", "i32,u32,b->", b, joaat("blip_ambient_cash"), true)
            return true
        end
        return false
    end

    function Buyer.open(drug, qty, dollars, bx, by, z, extra)
        if cast == nil then
            return nil, "the game's characters are missing"
        end
        if deal ~= nil then
            return nil, "a buyer is already waiting"
        end
        deal = { drug = drug, qty = qty, price = dollars, rate = dollars / qty, x = bx, y = by, z = z, exact = false, tries = 0 }
        for k, v in pairs(extra or {}) do
            deal[k] = v
        end
        local marked = if deal.pinned then true else mark(bx, by, z)
        wait, think, try = 0, 0, math.random(#MODELS - 3)
        log(string.format("buyer / %s / %d / $%d / at %.0f %.0f / marker %s", drug.name, qty, dollars, bx, by, tostring(marked)))
        return deal
    end

    function Buyer.find(drug, qty, dollars, x, y, z)
        if deal ~= nil then
            return nil, "a buyer is already waiting"
        end
        local bx, by = Buyer.spot(x, y)
        if bx == nil then
            return nil, "no dry land 1 to 8 km from here"
        end
        return Buyer.open(drug, qty, dollars, bx, by, z)
    end

    function Buyer.cancel()
        if deal ~= nil then
            log("buyer cancelled / " .. deal.drug.name)
        end
        deal = nil
        unmark()
        put_away()
    end

    -- The hand-over: at the sale the player reaches out with what he sells and
    -- the buyer takes it. The game's clips for a small item put into, and taken
    -- out of, a storage at hand height (the ones the Vice Hustling mod, by
    -- sylvester, is known to play): a reach forward with the right hand. A clip
    -- is asked for, played once the game has it (or dropped after 1.5 s), and
    -- stopped when it is over.
    local GIVE = { dict = "gameplay@interaction_prop@veh_storage@storage@no_tg_60cm@sml_item_generic@stow@stand@hold_rh", clip = "rf_enter" }
    local TAKE = { dict = "gameplay@interaction_prop@veh_storage@storage@no_tg_60cm@sml_item_generic@remove@stand@hold_rh", clip = "rf_enter" }
    local CLIP_WAIT, CLIP_LASTS = 1.5, 1.7 -- seconds
    local acts = {} -- the clips under way: { who, d, c, age, at }
    local function act(who, clip)
        local d, c = joaat(clip.dict), joaat(clip.clip)
        if pcall(vise.native.call, "STREAMING::REQUEST_ANIM_DICT", "u32->", d) then
            table.insert(acts, { who = who, d = d, c = c, age = 0, at = nil })
        end
    end
    local function acts_step(dt)
        for i = #acts, 1, -1 do
            local a = acts[i]
            a.age += dt
            if a.at == nil then
                local ok, there = pcall(vise.native.call, "STREAMING::HAS_ANIM_DICT_LOADED", "u32->b", a.d)
                if ok and there == true then
                    -- the block of settings the game takes: dictionary and clip at 0x08 and
                    -- 0x0C, rate and weight at 0x14 and 0x18, blend in and out at 0x20 and
                    -- 0x24, time at 0x28 (-1: the whole clip), flags at 0x38 (0: once)
                    local p = buffer.create(0x90)
                    buffer.writeu32(p, 0x08, a.d)
                    buffer.writeu32(p, 0x0C, a.c)
                    buffer.writef32(p, 0x14, 1.0)
                    buffer.writef32(p, 0x18, 1.0)
                    buffer.writef32(p, 0x20, 0.2)
                    buffer.writef32(p, 0x24, 0.3)
                    buffer.writei32(p, 0x28, -1)
                    buffer.writeu32(p, 0x38, 0)
                    local played = pcall(vise.native.call, "TASK::PLAY_ENTITY_SCRIPTED_ANIM", "h,buf->", a.who, p)
                    log(string.format("hand-over clip %08x / %s", a.d, if played then "played" else "the game would not play it"))
                    a.at = a.age
                    if not played then
                        a.at = -CLIP_LASTS
                    end
                elseif a.age > CLIP_WAIT then
                    log(string.format("hand-over clip %08x / its set did not load in %.1f s", a.d, CLIP_WAIT))
                    pcall(vise.native.call, "STREAMING::REMOVE_ANIM_DICT", "u32->", a.d)
                    table.remove(acts, i)
                end
            elseif a.age >= a.at + CLIP_LASTS then
                pcall(vise.native.call, "TASK::STOP_ANIM_TASK", "h,u32,u32,f32->", a.who, a.d, a.c, -4.0)
                pcall(vise.native.call, "STREAMING::REMOVE_ANIM_DICT", "u32->", a.d)
                table.remove(acts, i)
            end
        end
    end
    -- `player`: the handle of the player's character. Called at the sale, before finish().
    local handing = false
    function Buyer.hand_over(player)
        if type(player) == "string" then
            act(player, GIVE)
        end
        if ped ~= nil then
            act(ped, TAKE)
            handing = true
        end
    end

    -- The sale is done: the marker goes, he walks off and is removed later.
    function Buyer.finish()
        deal = nil
        unmark()
        if prompt ~= nil and okP then
            pcall(Prompt.remove, prompt)
        end
        prompt = nil
        if ped ~= nil then
            -- he walks off, once the hand-over has been played if there is one
            if handing then
                table.insert(leaving, { ped = ped, left = 45, walk = CLIP_WAIT + CLIP_LASTS })
            else
                pcall(vise.native.call, "TASK::TASK_WANDER_STANDARD", "h,f32,i32->", ped, 40000.0, 0)
                table.insert(leaving, { ped = ped, left = 45 })
            end
            handing = false
            ped = nil
        end
    end

    -- (1.2.1) Not on a roof. The walkable ground nearest to a spot that lies
    -- inside a building is often its roof. A point is taken for a roof (or a
    -- deck, a bridge) when there is ground again a few metres under it.
    local ROOF_UNDER, ROOF_DEEP = 2.5, 80 -- metres under the point: from where, and down to where, ground is looked for
    local AROUND = { 12, 24, 36 } -- metres from the spot: where else to look when it is on a roof
    local function ground_under(x, y, from)
        local outZ, outN = buffer.create(4), buffer.create(16)
        local ok, hit = pcall(vise.native.call, "MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD", "v3,buf,buf->b", x, y, from, outZ, outN)
        if ok and hit == true then
            local g = buffer.readf32(outZ, 0)
            if g == g and g < from + 0.5 then
                return g
            end
        end
        return nil
    end
    local function on_roof(x, y, z)
        local g = ground_under(x, y, z - ROOF_UNDER)
        return g ~= nil and g > z - ROOF_DEEP, g
    end
    local function walkable(x, y, z, reach)
        local ok, nx, ny, nz = pcall(vise.native.call, "PATH::_FIND_CLOSEST_NAVMESH_POINT", "v3,f32,i32->v3", x, y, z, reach, 3)
        if ok and type(nx) == "number" and type(ny) == "number" and type(nz) == "number" and nx == nx and not (nx == 0 and ny == 0) then
            return nx, ny, nz
        end
        return nil
    end
    -- Walkable ground for the spot that is not a roof -> x, y, z, "street" or
    -- "roof" (nothing better was found); nil: no walkable ground at all yet
    local function street(sx, sy, pz)
        local x, y, z = walkable(sx, sy, pz, 40.0)
        if x == nil then
            return nil
        end
        local roof, under = on_roof(x, y, z)
        if not roof then
            return x, y, z, "street"
        end
        -- around the spot, from the level of the ground under that roof
        local base = under or pz
        local turn = math.random() * math.pi * 2
        for _, far in ipairs(AROUND) do
            for k = 0, 7 do
                local a = turn + k * math.pi / 4
                local cx, cy, cz = walkable(sx + math.cos(a) * far, sy + math.sin(a) * far, base, 12.0)
                if cx ~= nil and cz < z - 1.5 and not on_roof(cx, cy, cz) then
                    return cx, cy, cz, "street", z
                end
            end
        end
        return x, y, z, "roof"
    end
    Buyer.street = street

    -- (1.2.7) By a road. The roads of the land (lc_roads) are open to the sky:
    -- the ground found under a point of a road, looked for from above, is the
    -- street and never a roof. So the buyer waits by the road nearest to his
    -- spot: on walkable ground at the level of that road, a few metres from its
    -- middle, or on the road itself when nothing walkable is found there.
    local ROAD_REACH, ROAD_SIDE, ROAD_STEP = 250, 6, 3 -- metres: how far a road may be; off its middle; how far from its level
    local roadSegs = nil
    local function road_segs()
        if roadSegs == nil then
            roadSegs = {}
            for part = 1, 9 do
                local ok, lines = pcall(require, "lc_roads_" .. part)
                if not ok or type(lines) ~= "table" then
                    break
                end
                for _, l in ipairs(lines) do
                    if l[1] >= 1 then -- streets and lanes: nobody waits by a highway
                        for i = 2, #l - 3, 2 do
                            table.insert(roadSegs, { l[i], l[i + 1], l[i + 2], l[i + 3] })
                        end
                    end
                end
            end
        end
        return roadSegs
    end
    -- -> x, y, z, "road" or "roadside", metres from the spot; or nil and why
    -- ("wait": the game does not know the ground there yet)
    local function by_road(sx, sy, pz)
        if not okN or Nav.resolve_ground_z == nil then
            return nil, "no ground probe"
        end
        local best = {} -- the few nearest pieces of road: { metres, x, y }
        for _, g in ipairs(road_segs()) do
            local dx, dy = g[3] - g[1], g[4] - g[2]
            local len2 = dx * dx + dy * dy
            local t = if len2 > 0 then math.clamp(((sx - g[1]) * dx + (sy - g[2]) * dy) / len2, 0, 1) else 0
            local cx, cy = g[1] + dx * t, g[2] + dy * t
            local d = math.sqrt((sx - cx) ^ 2 + (sy - cy) ^ 2)
            if d <= ROAD_REACH and (#best < 5 or d < best[#best][1]) then
                -- off the middle of the road, on the side of the spot
                local px, py = cx, cy
                if d > 0.5 then
                    local off = math.min(ROAD_SIDE, d)
                    px, py = cx + (sx - cx) / d * off, cy + (sy - cy) / d * off
                end
                table.insert(best, { d, px, py })
                table.sort(best, function(a, b)
                    return a[1] < b[1]
                end)
                best[6] = nil
            end
        end
        if #best == 0 then
            return nil, "no road near"
        end
        local unknown, side = false, nil
        for _, c in ipairs(best) do
            local okG, g, hit = pcall(Nav.resolve_ground_z, c[2], c[3], pz, pz)
            if okG and type(g) == "number" and hit == true then
                local x, y, z = walkable(c[2], c[3], g, 10.0)
                if x ~= nil and math.abs(z - g) <= ROAD_STEP then
                    return x, y, z, "road", c[1]
                end
                side = side or { c[2], c[3], g, c[1] }
            else
                unknown = true
            end
        end
        if side ~= nil then
            return side[1], side[2], side[3], "roadside", side[4]
        end
        return nil, if unknown then "wait" else "no ground"
    end
    Buyer.by_road = by_road

    -- Puts the spot on ground a character can stand on, now that the game has
    -- loaded it, then asks for the character.
    local function place(pz)
        local d = deal
        if not d.exact then
            local rx, ry, rz, how, far = by_road(d.x, d.y, pz)
            if rx == nil and ry == "wait" and d.tries < 4 then
                -- the ground by the road is not known yet: a little later
                d.tries += 1
                wait = 1
                return
            end
            local x, y, z, what, was = rx, ry, rz, how, nil
            if rx == nil then
                x, y, z, what, was = street(d.x, d.y, pz)
            end
            if x ~= nil then
                d.x, d.y, d.z, d.exact = x, y, z, true
                if d.pinned and d.order ~= nil then
                    -- the marker of his order moves to where he really stands
                    Buyer.unpin(d.order)
                    Buyer.pin(d.order, x, y, z)
                else
                    mark(x, y, z)
                end
                log(string.format("buyer spot / walkable ground at %.1f %.1f %.1f%s", x, y, z,
                    if what == "road" then string.format(" / by the road, %d m from his spot", math.floor((far or 0) + 0.5))
                    elseif what == "roadside" then string.format(" / on the edge of the road, %d m from his spot", math.floor((far or 0) + 0.5))
                    elseif what == "roof" then " / looks like a roof, nothing lower around"
                    elseif was ~= nil then string.format(" / moved off a roof at %.1f", was) else ""))
            else
                d.tries += 1
                if d.tries < 4 then
                    wait = 1
                    return
                end
                -- no walkable ground was given: the ground under the spot, as it
                -- is; looked for from the player's level first (from high above,
                -- the first ground met is a roof)
                local gz = ground_under(d.x, d.y, pz + 2)
                if gz == nil then
                    gz = pz
                    if okN and Nav.resolve_ground_z ~= nil then
                        local okG, g, hit = pcall(Nav.resolve_ground_z, d.x, d.y, pz + 30, pz)
                        if okG and type(g) == "number" and hit == true then
                            gz = g
                        end
                    end
                end
                d.z, d.exact = gz, true
                log(string.format("buyer spot / no walkable ground found, kept %.1f %.1f %.1f", d.x, d.y, gz))
            end
        end
        local model = MODELS[try]
        local hash = Npc.resolve_model_hash(model)
        local okV, valid = false, nil
        if hash ~= nil then
            okV, valid = pcall(vise.native.call, "STREAMING::IS_MODEL_VALID", "u64->b", hash)
        end
        if hash == nil or (okV and valid == false) then
            log("buyer model unknown to the game / " .. model)
            try = try % #MODELS + 1
            wait = 0.5
            return
        end
        pending = true
        cast:spawn_async({
            model = model,
            x = d.x, y = d.y, z = d.z,
            timeout_ms = 8000,
            heading = 0,
            snap_ground = true,
            invincible = false,
            block_non_temp_events = true,
            mission_entity = true,
            behavior = "none",
            tag = "buyer",
        }, function(spawned, err)
            pending = false
            if spawned ~= nil and deal == d then
                ped = spawned
                pcall(Npc.clear_tasks, spawned, true)
                log(string.format("buyer in place / %s / %.1f %.1f %.1f", model, d.x, d.y, d.z))
            elseif spawned ~= nil then
                pcall(cast.delete, cast, spawned) -- the deal ended meanwhile
            else
                wait = 1
                try = try % #MODELS + 1
                log("buyer did not appear / " .. model .. " / " .. tostring(err))
            end
        end)
    end

    function Buyer.tick(dt, x, y, z)
        if cast == nil then
            return false
        end
        cast:tick(dt)
        acts_step(dt)
        for i = #leaving, 1, -1 do
            local l = leaving[i]
            if l.walk ~= nil then
                l.walk -= dt
                -- as soon as his clip is over (or was not played)
                local busy = false
                for _, a in ipairs(acts) do
                    busy = busy or a.who == l.ped
                end
                if l.walk <= 0 or not busy then
                    l.walk = nil
                    pcall(vise.native.call, "TASK::TASK_WANDER_STANDARD", "h,f32,i32->", l.ped, 40000.0, 0)
                end
            end
            l.left -= dt
            if l.left <= 0 then
                pcall(cast.delete, cast, l.ped)
                table.remove(leaving, i)
            end
        end
        if deal == nil then
            return false
        end
        if wait > 0 then
            wait -= dt
        end
        think -= dt
        if think <= 0 and x ~= nil then
            think = 0.5
            local d = math.sqrt((deal.x - x) ^ 2 + (deal.y - y) ^ 2)
            if ped ~= nil and not exists(ped) then
                log("buyer is gone")
                put_away()
                wait = 5
            elseif ped ~= nil and d > LEAVE then
                put_away()
            elseif ped == nil and not pending and wait <= 0 and d <= NEAR then
                place(z or deal.z)
            elseif ped ~= nil and okP and (prompt == nil or not Prompt.exists(prompt)) then
                local id, err = Prompt.on(ped, "SELL " .. string.upper(deal.drug.name))
                prompt = id
                if id == nil then
                    wait = 2
                    log("buyer prompt failed / " .. tostring(err))
                end
            end
        end
        if prompt ~= nil and okP then
            return Prompt.pressed(prompt)
        end
        return false
    end

    if vise.on_unload ~= nil then
        pcall(vise.on_unload, unmark)
    end

    return Buyer
end
