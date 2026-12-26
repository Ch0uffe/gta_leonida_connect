-- Leonida Connect: trouble (`scripts/lib/lc_trouble.luau`)
--
-- Two things a deal can bring on the player.
--
-- The police. A deal with a buyer who came once is done in the open, with
-- somebody the player does not know: now and then a cop sees it, and the
-- player is wanted. Never with a customer: those deals are discreet.
--
-- Revenge. A customer the player lost (short orders once too often) does not
-- let it go. Some minutes of play later he is back, with armed friends, to
-- kill the player. Who is owed a visit is kept with the mod's data.
--
--   local Trouble = require("lc_trouble")(vise, log)
--   Trouble.seen(grams, sure?, level) -> stars or nil, patrols   after a deal with a one-time buyer: the police
--       may have seen it; how likely, how many stars and patrols depend on the dealer's level (Trouble.police)
--   Trouble.wanted(stars) -> stars or nil   the player is wanted (never fewer stars than he has)
--   Trouble.patrols(x, y, z) -> how many     two police cars with their officers appear near the player
--   Trouble.officers() -> how many are out   Trouble.cars() -> how many of their cars were found
--   Trouble.setup(places, gangs)            the gangs and their places (the mod's data)
--   Trouble.turf(x, y) -> gang or nil       Trouble.heat(gang id) -> 0 to 100
--   Trouble.dealt(x, y, grams) -> gang, heat before, heat after   a deal was done there
--   Trouble.trap_chance(x, y) -> chance, gang   Trouble.ambush(gang, x, y, z) -> how many came
--   Trouble.revenge(name, seconds?)         that former customer will come back (seconds: in how long; else at random)
--   Trouble.tick(dt, x, y, z, busy) -> "attack", name, how many came   when a crew has just appeared
--   Trouble.pending() -> { { name, left } }  Trouble.attackers() -> how many are out   Trouble.reset()

return function(vise, log)
    local Trouble = {}

    -- The police, by the dealer's level (0.50): the bigger he is, the more the
    -- police look out for him. `to`: up to that level; `chance`: that a deal with
    -- a one-time buyer is seen; `stars`: what it brings; `patrols`: how many
    -- police cars appear near him.
    local POLICE = {
        { to = 7, chance = 0.04, stars = 2, patrols = 1 },
        { to = 12, chance = 0.12, stars = 3, patrols = 2 },
        { to = 99, chance = 0.18, stars = 3, patrols = 2 },
    }
    Trouble.police = POLICE
    -- (1.1.1) The chances that a deal is seen grow with every level, from the
    -- first figure at level 1 to the second at the top level (the tiers above
    -- still say how many stars and patrols; their `chance` is no longer used).
    local SEEN = { 0.04, 0.18 }
    Trouble.seenAt = SEEN
    Trouble.levels = 20
    local function seen_at(level)
        local top = math.max(2, Trouble.levels)
        return SEEN[1] + (SEEN[2] - SEEN[1]) * (math.clamp(level or 1, 1, top) - 1) / (top - 1)
    end
    Trouble.chance = nil -- (tests, Debug) a chance that replaces the level's
    Trouble.police = POLICE
    local function police_tier(level)
        for i, t in ipairs(POLICE) do
            if (level or 1) <= t.to then
                return t, i
            end
        end
        return POLICE[#POLICE], #POLICE
    end
    Trouble.police_tier = police_tier
    -- Two patrols appear near the player when a deal is seen (see "The patrols").
    -- The car's model: the Buffalo on its police kit (the patrol car of Vice
    -- Beach), the Stanier on its police kit, then the plain Stanier.
    local PATROLS, OFFICERS = 2, 2
    local PATROL_RING = { 20, 35 } -- metres from the player (0.50.2: nearer; it was 45 to 70)
    -- (0.50.2) The officers come on foot: the police cars are off (the car, its
    -- seats and its siren worked, but the user wants the officers alone). True
    -- brings the cars back.
    Trouble.withCars = false
    Trouble.perPatrol = OFFICERS
    local CARS = { "0x006FB8715D528CAE", "0xBF0A70C52349C98F", "stanierg2" }
    local COPS = { "s_m_x_vb_policeambient_00", "s_m_x_wb_policeambient_00", "s_m_x_kc_policeambient_00", "s_m_x_lc_policeambient_00", "s_m_x_ca_policeambient_00" }
    local AFTER = { 120, 600 } -- seconds before a lost customer is back (1.0.2: 2 to 10 minutes, it was 5 to 20)
    local CREW = { 2, 3 } -- how many friends he brings
    local RING = { 35, 55 } -- metres from the player where they appear
    -- The people who come. Gang and street models; the first the game knows is used.
    local MODELS = { "g_m_m_san4san_00", "a_m_y_aa_streetwear_casual_mixed_mid_00", "a_m_y_aa_hiphop_casual_mixed_mid_00", "a_m_x_aa_urbanredneck_mixed_mixed_mid_00" }

    local okD, Npc = pcall(require, "npc_director")
    if not okD then
        log("npc_director missing, no revenge crews. " .. tostring(Npc))
    end
    local cast = if okD then Npc.Director.new({ auto_cleanup_on_unload = true, default_cleanup_mode = "delete" }) else nil

    local function me()
        local ok, ped = pcall(vise.native.call, "PLAYER::PLAYER_PED_ID", "->h")
        return if ok then ped else nil
    end

    local alive -- (defined with the crews, further down)
    local GONE, LAST = 300, 600 -- metres and seconds after which a crew or the patrols are put away
    -- The police ---------------------------------------------------------
    function Trouble.wanted(stars)
        local ped = me()
        if ped == nil then
            return nil
        end
        local okG, now = pcall(vise.native.call, "PLAYER::GET_PLAYER_WANTED_LEVEL", "h->i32", ped)
        if okG and type(now) == "number" and now >= stars then
            return nil -- wanted already, that much or more
        end
        local ok = pcall(vise.native.call, "PLAYER::SET_PLAYER_WANTED_LEVEL", "h,i32->", ped, stars)
        log(string.format("police / %d star%s / %s", stars, if stars == 1 then "" else "s", if ok then "set" else "refused by the game"))
        return if ok then stars else nil
    end

    -- `sure` (Debug): seen for certain
    -- -> the stars, and how many patrols to send
    -- (1.0.6) How watched a spot is: the police see more of what happens near
    -- their stations, and less of what happens far from all of them.
    local WATCH = {
        { within = 700, factor = 2.0, name = "High" },
        { within = 1500, factor = 1.25, name = "Medium" },
        { within = math.huge, factor = 0.75, name = "Low" },
    }
    Trouble.watchLevels = WATCH
    local stations = {}
    function Trouble.set_police(list)
        stations = {}
        for _, p in ipairs(list or {}) do
            if type(p.x) == "number" and type(p.y) == "number" then
                table.insert(stations, p)
            end
        end
    end
    -- -> the factor on the chances, the word for it, the nearest station and how far it is
    -- (no spot, or no station known: nothing changes)
    function Trouble.watch(x, y)
        if x == nil or y == nil or #stations == 0 then
            return 1, nil, nil, nil
        end
        local best, nearest = math.huge, nil
        for _, p in ipairs(stations) do
            local d = math.sqrt((p.x - x) ^ 2 + (p.y - y) ^ 2)
            if d < best then
                best, nearest = d, p
            end
        end
        for _, w in ipairs(WATCH) do
            if best <= w.within then
                return w.factor, w.name, nearest, best
            end
        end
        return 1, nil, nearest, best
    end
    -- the chances that a deal there, at that level, is seen (what Trouble.seen rolls against)
    function Trouble.police_chance(level, x, y)
        return math.min(1, seen_at(level) * (Trouble.watch(x, y)) * (Trouble.policeScale or 1))
    end
    function Trouble.seen(grams, sure, level, x, y)
        local tier = police_tier(level)
        if not sure and math.random() >= (Trouble.chance or Trouble.police_chance(level, x, y)) then
            return nil
        end
        local stars = Trouble.wanted(tier.stars)
        return stars, if stars then tier.patrols else 0
    end

    -- The patrols (0.49): two police cars near the player, sirens on, two
    -- officers in each, who come after him.
    --   1. the car's model is asked for, then the car itself, of VISE
    --      (VISE::_CREATE_VEHICLE, as Perpetuity does for its crews' cars);
    --   2. the car is looked for where it was asked (the vehicles near that
    --      spot, less those that were there before);
    --   3. two officers are made beside it and put on its front seats, its
    --      siren is switched on, and they are sent after the player.
    -- If the car does not turn up, the officers come on foot.
    local ZERO = string.rep("\0", 16)
    local squad = nil -- { patrols = { ... }, peds = {}, cars = {}, pending, age }
    local function first_valid(models)
        for _, m in ipairs(models) do
            local hash = if m:sub(1, 2) == "0x" then m else Npc.resolve_model_hash(m)
            if hash ~= nil then
                local ok, valid = pcall(vise.native.call, "STREAMING::IS_MODEL_VALID", "u64->b", hash)
                if not (ok and valid == false) then
                    return m, hash
                end
            end
        end
        return nil
    end
    local function ground(x, y, z, a, d)
        local ok, nx, ny, nz = pcall(vise.native.call, "PATH::_FIND_CLOSEST_NAVMESH_POINT", "v3,f32,i32->v3", x + math.cos(a) * d, y + math.sin(a) * d, z, 30.0, 3)
        if ok and type(nx) == "number" and type(ny) == "number" and type(nz) == "number" and nx == nx and not (nx == 0 and ny == 0) then
            return nx, ny, nz
        end
        return nil
    end
    -- the vehicles within `r` metres of a spot: { [handle] = true }, or nil if the game does not say
    local function vehicles_near(x, y, z, r)
        local okS, set = pcall(vise.native.call, "ITEMSETS::CREATE_ITEMSET", "b->i32", true)
        if not okS or type(set) ~= "number" or set < 0 then
            return nil
        end
        local found = {}
        local ok = pcall(function()
            local n = vise.native.call("ENTITY::_GET_ENTITIES_NEAR_POINT", "v3,f32,i32,i32->i32", x, y, z, r, set, 2)
            if type(n) ~= "number" or n < 0 or n > 48 then
                error("count")
            end
            for i = 0, n - 1 do
                local item = vise.native.call("ITEMSETS::GET_INDEXED_ITEM_IN_ITEMSET", "i32,i32->i32", i, set)
                local h = vise.native.call("MISC::_GET_VEHICLE_FROM_INDEXED_ITEM", "i32->h", item)
                if type(h) == "string" and h ~= ZERO then
                    found[h] = true
                end
            end
        end)
        pcall(vise.native.call, "ITEMSETS::DESTROY_ITEMSET", "i32->", set)
        return if ok then found else nil
    end
    local function send_after_player(ped)
        if Npc.give_loadout ~= nil and Npc.LOADOUTS ~= nil then
            pcall(Npc.give_loadout, ped, Npc.LOADOUTS.POLICE_OFFICER)
        end
        local player = me()
        if player ~= nil and Npc.set_combat_target ~= nil then
            pcall(Npc.set_combat_target, ped, player)
        end
    end
    -- the officers of one patrol: on the front seats of its car if there is one, else on foot
    local function crew_of(p)
        local mine = squad
        p.state = "crew"
        if p.cop == nil or mine == nil then
            return
        end
        for k = 1, OFFICERS do
            mine.pending += 1
            cast:spawn_async({
                model = p.cop,
                x = p.x + 3, y = p.y + (k - 1) * 1.5, z = p.z,
                timeout_ms = 8000,
                heading = 0,
                snap_ground = true,
                invincible = false,
                mission_entity = true,
                behavior = "none",
                tag = "police",
            }, function(spawned, err)
                mine.pending -= 1
                if spawned == nil then
                    log("police / an officer did not appear / " .. tostring(err))
                    return
                end
                table.insert(mine.peds, spawned)
                local seated = false
                if p.car ~= nil then
                    seated = pcall(vise.native.call, "PED::SET_PED_INTO_VEHICLE", "h,h,i32->", spawned, p.car, if k == 1 then -1 else 0)
                    if seated and k == 1 then
                        -- lights and siren, like a patrol on a call
                        local okSiren = pcall(vise.native.call, "VEHICLE::SET_VEHICLE_SIREN", "h,b->", p.car, true)
                        log(string.format("police / patrol %d / driver seated, siren %s", p.index, if okSiren then "on" else "refused"))
                    end
                end
                if not seated and k == 1 then
                    log(string.format("police / patrol %d / on foot (%s)", p.index, if p.car then "the seat was refused" else "no car"))
                end
                send_after_player(spawned)
            end)
        end
    end
    function Trouble.patrols(x, y, z, count)
        if cast == nil or x == nil or squad ~= nil or (count or PATROLS) < 1 then
            return 0
        end
        local cop = first_valid(COPS)
        local car = nil
        if Trouble.withCars then
            _, car = first_valid(CARS)
        end
        local a0 = math.random() * 2 * math.pi
        squad = { patrols = {}, peds = {}, cars = {}, pending = 0, age = 0 }
        for i = 1, math.min(count or PATROLS, PATROLS) do
            -- the two come from opposite sides
            local a = a0 + (i - 1) * math.pi
            local nx, ny, nz = ground(x, y, z or 0, a, PATROL_RING[1] + math.random() * (PATROL_RING[2] - PATROL_RING[1]))
            if nx ~= nil then
                local p = { index = i, x = nx, y = ny, z = nz, heading = (math.deg(a) + 90) % 360, cop = cop, model = car, age = 0, state = if car then "model" else "nocar" }
                if car ~= nil then
                    pcall(vise.native.call, "STREAMING::REQUEST_MODEL", "u64->", car)
                end
                table.insert(squad.patrols, p)
                log(string.format("police / patrol %d / car %s, officers %s / at %.0f %.0f", i, tostring(car), tostring(cop), nx, ny))
            end
        end
        if #squad.patrols == 0 then
            squad = nil
            log("police / no ground for a patrol near the player")
            return 0
        end
        return #squad.patrols
    end
    function Trouble.officers()
        return if squad then #squad.peds + squad.pending else 0
    end
    function Trouble.cars()
        return if squad then #squad.cars else 0
    end
    -- The patrols are taken out of the game: the officers and their cars together.
    -- (0.50.1: the officers alone were deleted and their car given back to the
    -- game, which left a police car driving after the player with nobody in it.)
    local function patrols_away()
        if squad == nil then
            return
        end
        for _, officer in ipairs(squad.peds) do
            pcall(function()
                cast:delete(officer)
            end)
        end
        for _, car in ipairs(squad.cars) do
            local b = buffer.create(16)
            buffer.writestring(b, 0, car, 16)
            pcall(vise.native.call, "ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", car, true, true)
            pcall(vise.native.call, "ENTITY::DELETE_ENTITY", "buf->", b)
        end
        log("police / the patrols are put away")
        squad = nil
    end
    -- The chase is over: they stop where they are, sirens off, and are taken
    -- out once the player is some way off (or after LEAVE_LAST seconds).
    local LEAVE_FAR, LEAVE_LAST = 100, 45
    local function stand_down()
        for _, officer in ipairs(squad.peds) do
            pcall(Npc.clear_tasks, officer, true)
        end
        for _, car in ipairs(squad.cars) do
            pcall(vise.native.call, "VEHICLE::SET_VEHICLE_SIREN", "h,b->", car, false)
        end
        squad.leaving = 0
        log("police / the patrols stand down")
    end
    local function patrols_tick(dt, x, y)
        if squad == nil then
            return
        end
        squad.age += dt
        for _, p in ipairs(squad.patrols) do
            p.age += dt
            if p.state == "nocar" then
                crew_of(p)
            elseif p.state == "model" then
                -- the car: asked for once its model is in memory (five seconds at most, then asked for anyway)
                local okL, loaded = pcall(vise.native.call, "STREAMING::HAS_MODEL_LOADED", "u64->b", p.model)
                if (okL and loaded == true) or p.age > 5 then
                    p.before = vehicles_near(p.x, p.y, p.z, 8) or {}
                    local ok, result = pcall(vise.native.call, "VISE::_CREATE_VEHICLE", "u64,v3,f32->i32", p.model, p.x, p.y, p.z + 0.5, p.heading)
                    if ok and result == 1 then
                        p.state, p.asked = "car", p.age
                    elseif not ok or result ~= 0 or p.age > 8 then
                        log(string.format("police / patrol %d / car %s", p.index, if not ok then "refused by VISE: " .. tostring(result) else "answer " .. tostring(result)))
                        pcall(vise.native.call, "STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", p.model)
                        crew_of(p)
                    end
                end
            elseif p.state == "car" then
                -- the car is looked for where it was asked, four seconds at most
                p.look = (p.look or 0) - dt
                if p.look <= 0 then
                    p.look = 0.25
                    local near = vehicles_near(p.x, p.y, p.z, 8)
                    for h in pairs(near or {}) do
                        if p.car == nil and not p.before[h] then
                            p.car = h
                        end
                    end
                    if p.car ~= nil or p.age - p.asked > 4 then
                        pcall(vise.native.call, "STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", p.model)
                        if p.car ~= nil then
                            pcall(vise.native.call, "ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", p.car, true, true)
                            table.insert(squad.cars, p.car)
                        end
                        log(string.format("police / patrol %d / car %s", p.index, if p.car then "found" else "asked for but not found"))
                        crew_of(p)
                    end
                end
            end
        end
        squad.wait = (squad.wait or 0) - dt
        if squad.wait > 0 or squad.pending > 0 then
            return
        end
        squad.wait = 2
        for _, p in ipairs(squad.patrols) do
            if p.state ~= "crew" then
                return
            end
        end
        -- they are put away once the player is not wanted any more, has left them
        -- far behind, or after ten minutes
        local okW, stars = pcall(vise.native.call, "PLAYER::GET_PLAYER_WANTED_LEVEL", "h->i32", me())
        local up, far = 0, true
        for _, officer in ipairs(squad.peds) do
            if alive(officer) then
                up += 1
                local ok, px, py = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", officer, true)
                if x == nil or not ok or type(px) ~= "number" or math.sqrt((px - x) ^ 2 + (py - y) ^ 2) < GONE then
                    far = false
                end
            end
        end
        if squad.leaving ~= nil then
            -- standing down: gone once nobody is near to see it, or soon enough anyway
            squad.leaving += 2
            local near = false
            for _, officer in ipairs(squad.peds) do
                local ok, px, py = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", officer, true)
                if x ~= nil and ok and type(px) == "number" and math.sqrt((px - x) ^ 2 + (py - y) ^ 2) < LEAVE_FAR then
                    near = true
                end
            end
            if not near or squad.leaving >= LEAVE_LAST then
                patrols_away()
            end
        elseif (up > 0 and far) or squad.age > LAST then
            patrols_away() -- left far behind: nobody sees them go
        elseif (okW and stars == 0 and squad.age > 10) or (up == 0 and squad.age > 60) then
            stand_down()
        end
    end

    -- Revenge ------------------------------------------------------------
    local owed = {} -- { name, left }: who comes back, in how many seconds of play
    local crew = nil -- the one that is out: { name, peds = {}, pending, age, wait }
    local saveIn = 30
    local function save()
        pcall(function()
            vise.storage.set("revenge", owed)
        end)
    end
    do
        local ok, v = pcall(function()
            return vise.storage.get("revenge")
        end)
        if ok and type(v) == "table" then
            for _, r in ipairs(v) do
                if type(r) == "table" and type(r.name) == "string" and type(r.left) == "number" then
                    table.insert(owed, { name = r.name, left = math.max(0, r.left) })
                end
            end
        end
    end

    function Trouble.revenge(name, seconds)
        local left = if type(seconds) == "number" then seconds else AFTER[1] + math.random() * (AFTER[2] - AFTER[1])
        table.insert(owed, { name = name, left = left })
        save()
        log(string.format("revenge / %s / in %.0f s of play", name, left))
    end

    function Trouble.pending()
        return owed
    end

    function Trouble.attackers()
        return if crew then #crew.peds + crew.pending else 0
    end

    function alive(handle)
        local ok, yes = pcall(vise.native.call, "ENTITY::DOES_ENTITY_EXIST", "h->b", handle)
        if not ok or yes ~= true then
            return false
        end
        local okDead, dead = pcall(vise.native.call, "ENTITY::IS_ENTITY_DEAD", "h->b", handle)
        return not (okDead and dead == true)
    end

    -- They appear on walkable ground some way from a spot, armed, and come for the
    -- player. `what`: "revenge" or "ambush" (for the log and the tag); `models`:
    -- theirs, the first the game knows (else the street ones); `ring`: how far
    -- from the spot; `n`: how many.
    -- `spots` (optional): where each one stands, { { x, y } }; else they stand
    -- together, at a distance from x, y taken in `ring`.
    local function send(what, name, x, y, z, models, ring, n, spots)
        local m = nil
        for _, list in ipairs({ models or {}, MODELS }) do
            for _, candidate in ipairs(list) do
                local hash = if m == nil then Npc.resolve_model_hash(candidate) else nil
                if hash ~= nil then
                    local ok, valid = pcall(vise.native.call, "STREAMING::IS_MODEL_VALID", "u64->b", hash)
                    if not (ok and valid == false) then
                        m = candidate
                    end
                end
            end
        end
        if m == nil then
            log(what .. " / no model the game knows")
            return 0
        end
        local function ground(sx, sy, sz)
            local ok, gx, gy, gz = pcall(vise.native.call, "PATH::_FIND_CLOSEST_NAVMESH_POINT", "v3,f32,i32->v3", sx, sy, sz, 30.0, 3)
            if ok and type(gx) == "number" and type(gy) == "number" and type(gz) == "number" and gx == gx and not (gx == 0 and gy == 0) then
                return gx, gy, gz
            end
            return nil
        end
        local places = {}
        if spots ~= nil then
            -- each one on the ground nearest to his spot; where there is none, at the spot itself
            for _, sp in ipairs(spots) do
                local gx, gy, gz = ground(sp[1], sp[2], z)
                table.insert(places, if gx then { gx, gy, gz } else { sp[1], sp[2], z })
            end
            n = #places
        else
            local a = math.random() * 2 * math.pi
            local d = ring[1] + math.random() * (ring[2] - ring[1])
            local gx, gy, gz = ground(x + math.cos(a) * d, y + math.sin(a) * d, z)
            if gx == nil then
                return 0 -- no ground there: another try in a moment
            end
            for i = 1, n do
                table.insert(places, { gx + (i - 1) * 1.5, gy + ((i - 1) % 2) * 1.5, gz })
            end
        end
        if n < 1 then
            return 0
        end
        local nx, ny = places[1][1], places[1][2]
        crew = { name = name, peds = {}, pending = n, age = 0 }
        local mine = crew
        for i = 1, n do
            cast:spawn_async({
                model = m,
                x = places[i][1], y = places[i][2], z = places[i][3],
                timeout_ms = 8000,
                heading = 0,
                snap_ground = true,
                invincible = false,
                mission_entity = true,
                behavior = "combat_player",
                tag = what,
            }, function(spawned, err)
                mine.pending -= 1
                if spawned ~= nil then
                    table.insert(mine.peds, spawned)
                    -- a gun: the one loadout known for this build (a police officer's sidearm)
                    if Npc.give_loadout ~= nil and Npc.LOADOUTS ~= nil then
                        pcall(Npc.give_loadout, spawned, Npc.LOADOUTS.POLICE_OFFICER)
                    end
                    local player = me()
                    if player ~= nil and Npc.set_combat_target ~= nil then
                        pcall(Npc.set_combat_target, spawned, player)
                    end
                else
                    log(what .. " / one did not appear / " .. tostring(err))
                end
            end)
        end
        log(string.format("%s / %s / %d of them / %s / at %.0f %.0f", what, name, n, m, nx, ny))
        return n
    end

    -- Gangs (0.50) --------------------------------------------------------
    -- Dealing near a gang's places is dealing on its turf: each deal there
    -- raises the player's heat with that gang, which cools down slowly. And a
    -- deal with a one-time buyer may be a trap: seldom anywhere, more and more
    -- often on the turf of a gang that has had enough of him.
    local TURF = 700 -- metres around a gang's place that are its turf
    local HEAT_DEAL, HEAT_GRAMS, HEAT_MOST = 6, 20, 15 -- a deal: 6, plus 1 per 20 g, 15 at most
    -- (1.0.2) A turf order: a buyer who waits on a gang's turf, close to the
    -- player and at a good price. The gang notices: the deal adds HOT_HEAT more.
    local HOT_HEAT = 15
    local HOT_FAR = { 300, 2000 } -- metres from the player to the gang's place
    Trouble.hot = { HOT_HEAT, HOT_FAR[1], HOT_FAR[2] }
    local COOL = 120 -- seconds of play for one point of heat to go
    local TRAP, TRAP_HEAT = 0.02, 0.45 -- chances of a trap anywhere; what a heat of 100 adds
    local AMBUSH, AMBUSH_RING = { 3, 4 }, { 12, 25 }
    Trouble.turf_radius, Trouble.trap = TURF, { TRAP, TRAP_HEAT }
    local GANG_MODELS = {
        S4S = { "g_m_m_san4san_00", "g_m_m_san4san_grd_00" },
        M7 = { "g_m_m_m7mara_00", "g_m_m_m7mara_01" },
        Kingfishers = { "g_m_m_kingfishers_00" },
        FinalChapter = { "g_m_m_finalchapter_00" },
        Kolt = { "g_m_m_koltandassoc_00" },
        Polilla = { "g_m_m_polillanegra_00", "g_m_m_polillanegra_01" },
        Guardia = { "g_m_m_guardia_00" },
    }
    -- (1.0.4) An ambush on a gang's turf rallies the gang: its people who are
    -- around (the game's own, on the street) turn on the player too. They are
    -- known by their model: every model the game has for each gang.
    local GANG_PEOPLE = {
        S4S = { "g_m_m_san4san_00", "g_m_m_san4san_grd_00", "g_m_m_san4san_ldr_00", "g_m_m_san4san_cooks_00", "g_f_m_san4san_00" },
        M7 = { "g_m_m_m7mara_00", "g_m_m_m7mara_01", "g_m_m_m7mara_grd_00", "g_m_m_m7mara_ldr_00", "g_f_m_m7mara_00" },
        Kingfishers = { "g_m_m_kingfishers_00", "g_m_m_kingfishers_grd_00", "g_m_m_kingfishers_ldr_00", "g_f_m_kingfishers_00" },
        FinalChapter = { "g_m_m_finalchapter_00", "g_m_m_finalchapter_grd_00", "g_m_m_finalchapter_ldr_00", "g_f_m_finalchapter_00" },
        Kolt = { "g_m_m_koltandassoc_00", "g_m_m_koltandassoc_grd_00", "g_m_m_koltandassoc_ldr_00", "g_f_m_koltandassoc_00" },
        Polilla = { "g_m_m_polillanegra_00", "g_m_m_polillanegra_01", "g_m_m_polillanegra_02", "g_m_m_polillanegra_grd_00", "g_m_m_polillanegra_ldr_00",
            "g_f_m_polillanegra_00" },
        Guardia = { "g_m_m_guardia_00", "g_m_m_guardia_grd_00", "g_m_m_guardia_ldr_00", "g_f_m_guardia_00" },
    }
    local RALLY_REACH, RALLY_FOR, RALLY_EVERY = 80, 30, 3 -- metres around the player; seconds it goes on; seconds between two looks
    Trouble.rally = { RALLY_REACH, RALLY_FOR, RALLY_EVERY }
    -- a model as the game gives it and as its name resolves, written the same way
    local function model_key(v)
        if type(v) == "number" then
            v = string.format("%X", math.floor(v))
        elseif type(v) ~= "string" then
            return nil
        end
        local hex = string.upper((string.gsub(v, "^0[xX]", "")))
        hex = string.gsub(hex, "^0+", "")
        return if #hex > 0 then hex else nil
    end
    local peopleKeys = {} -- { [gang id] = { [model key] = true } }, made when first asked for
    local function people_of(id)
        if peopleKeys[id] == nil then
            local keys = {}
            for _, name in ipairs(GANG_PEOPLE[id] or {}) do
                local ok, hash = pcall(Npc.resolve_model_hash, name)
                local key = if ok then model_key(hash) else nil
                if key ~= nil then
                    keys[key] = true
                end
            end
            peopleKeys[id] = keys
        end
        return peopleKeys[id]
    end
    -- the game's people within `r` metres of a spot: a list of handles, or nil if the game does not say
    local function peds_near(x, y, z, r)
        local okS, set = pcall(vise.native.call, "ITEMSETS::CREATE_ITEMSET", "b->i32", true)
        if not okS or type(set) ~= "number" or set < 0 then
            return nil
        end
        local found = {}
        local ok = pcall(function()
            local n = vise.native.call("ENTITY::_GET_ENTITIES_NEAR_POINT", "v3,f32,i32,i32->i32", x, y, z, r, set, 1)
            if type(n) ~= "number" or n < 0 or n > 160 then
                error("count")
            end
            for i = 0, n - 1 do
                local item = vise.native.call("ITEMSETS::GET_INDEXED_ITEM_IN_ITEMSET", "i32,i32->i32", i, set)
                local h = vise.native.call("MISC::_GET_PED_FROM_INDEXED_ITEM", "i32->h", item)
                if type(h) == "string" and h ~= ZERO then
                    table.insert(found, h)
                end
            end
        end)
        pcall(vise.native.call, "ITEMSETS::DESTROY_ITEMSET", "i32->", set)
        return if ok then found else nil
    end
    -- The gang's people around the player turn on him. `skip`: { [handle] = true }
    -- for those already sent (the crew of the ambush, the ones rallied before).
    -- -> how many more, or nil if the game does not say who is around
    local function rally(id, x, y, z, skip)
        local keys = people_of(id)
        local player = me()
        if player == nil or next(keys) == nil or Npc.set_combat_target == nil then
            return nil
        end
        local around = peds_near(x, y, z, RALLY_REACH)
        if around == nil then
            return nil
        end
        local n = 0
        for _, ped in ipairs(around) do
            if ped ~= player and not skip[ped] then
                local ok, model = pcall(vise.native.call, "ENTITY::GET_ENTITY_MODEL", "h->u64", ped)
                local key = if ok then model_key(model) else nil
                if key ~= nil and keys[key] then
                    skip[ped] = true
                    pcall(Npc.set_combat_target, ped, player)
                    n += 1
                end
            end
        end
        return n
    end
    local places, gangs = {}, {}
    local heat = {} -- { [gang id] = 0 to 100 }
    local coolIn = COOL
    local function save_heat()
        pcall(function()
            vise.storage.set("heat", heat)
        end)
    end
    do
        local ok, v = pcall(function()
            return vise.storage.get("heat")
        end)
        if ok and type(v) == "table" then
            for id, h in pairs(v) do
                if type(id) == "string" and type(h) == "number" then
                    heat[id] = math.clamp(h, 0, 100)
                end
            end
        end
    end
    -- the gangs and their places, from the mod's data (the crews that belong to nobody have no turf)
    function Trouble.setup(dataPlaces, dataGangs)
        places, gangs = {}, {}
        for _, g in ipairs(dataGangs or {}) do
            if g.id ~= "Independent" then
                gangs[g.id] = g
            end
        end
        for _, p in ipairs(dataPlaces or {}) do
            if gangs[p.gang] ~= nil then
                table.insert(places, p)
            end
        end
    end
    -- whose turf a spot is on: the gang of the nearest of the places within reach, or nil
    function Trouble.turf(x, y)
        local best, gang = TURF, nil
        for _, p in ipairs(places) do
            local d = math.sqrt((p.x - x) ^ 2 + (p.y - y) ^ 2)
            if d <= best then
                best, gang = d, gangs[p.gang]
            end
        end
        return gang
    end
    -- a gang's place close to the player, for a turf order: one of those within
    -- reach, picked at random -> the place, its gang; nil if there is none
    function Trouble.near_place(x, y)
        local near = {}
        for _, p in ipairs(places) do
            local d = math.sqrt((p.x - x) ^ 2 + (p.y - y) ^ 2)
            if d >= HOT_FAR[1] and d <= HOT_FAR[2] then
                table.insert(near, p)
            end
        end
        if #near == 0 then
            return nil
        end
        local p = near[math.random(#near)]
        return p, gangs[p.gang]
    end
    function Trouble.heat(id)
        return heat[id] or 0
    end
    function Trouble.heats()
        return heat
    end
    -- a deal was done there -> the gang whose turf it is, the heat before and after
    -- `hot`: it was a turf order, which the gang takes worse
    function Trouble.dealt(x, y, grams, hot)
        local gang = Trouble.turf(x, y)
        if gang == nil then
            return nil
        end
        local before = heat[gang.id] or 0
        -- (Trouble.heatScale: the Street Diplomacy perk makes a deal count for less)
        local add = math.min(HEAT_MOST, HEAT_DEAL + math.floor(grams / HEAT_GRAMS)) + (if hot then HOT_HEAT else 0)
        heat[gang.id] = math.clamp(before + math.floor(add * (Trouble.heatScale or 1) + 0.5), 0, 100)
        save_heat()
        log(string.format("heat / %s / %d to %d", gang.name, before, heat[gang.id]))
        return gang, before, heat[gang.id]
    end
    -- chances that a deal there is a trap, and the gang behind it if it is on a turf
    function Trouble.trap_chance(x, y)
        local gang = Trouble.turf(x, y)
        if Trouble.trapChance ~= nil then
            return Trouble.trapChance, gang -- (tests) a chance that replaces the reckoning
        end
        return TRAP + (if gang then (heat[gang.id] or 0) / 100 * TRAP_HEAT else 0), gang
    end
    -- the trap closes: they are around the spot of the deal -> how many
    -- (1.1.1) A gang's ambush: HUNTERS of them, half on the player's left and
    -- half on his right, who do not let go: if he runs, they catch up with him.
    -- The only way out is to kill them all, and then a coin is tossed: the gang
    -- backs off (the heat goes down) or wants payback (it goes up).
    -- (1.2.1) How many: the hotter the gang, the more of them. { heat from, how many }
    local HUNTERS = { { 0, 4 }, { 40, 6 }, { 80, 8 }, { 100, 12 } }
    local function hunters_for(heatNow)
        local n = HUNTERS[1][2]
        for _, tier in ipairs(HUNTERS) do
            if heatNow >= tier[1] then
                n = tier[2]
            end
        end
        return n
    end
    local SIDE, ALONG = { 12, 18 }, 8 -- metres to the side of the player; metres between two of them, front to back
    local CAUGHT_UP = 6 -- seconds the player is out of their reach before they are on him again
    local HUNT_LONGEST = 900 -- seconds: a hunt that lasts that long is given up (somebody the game lost)
    local WON_DOWN, WON_UP = 30, 20 -- the heat that goes, or comes, once they are all dead
    Trouble.hunters, Trouble.won = hunters_for, { WON_DOWN, WON_UP }
    Trouble.coin = nil -- (tests) true: the heat goes down, false: it goes up
    -- `n` spots around the player, half on each side of the way he faces
    local function flanks(n)
        local player = me()
        if player == nil then
            return nil
        end
        local okP, px, py, pz = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", player, true)
        if not okP or type(px) ~= "number" then
            return nil
        end
        local okH, heading = pcall(vise.native.call, "ENTITY::GET_ENTITY_HEADING", "h->f32", player)
        local h = math.rad(if okH and type(heading) == "number" then heading else 0)
        local fx, fy = -math.sin(h), math.cos(h) -- the way he faces
        local rx, ry = math.cos(h), math.sin(h) -- his right
        local spots, each = {}, math.ceil(n / 2)
        for i = 1, n do
            local side = if i <= each then -1 else 1
            local row = (if i <= each then i else i - each) - (each + 1) / 2
            local out = SIDE[1] + math.random() * (SIDE[2] - SIDE[1])
            table.insert(spots, { px + rx * side * out + fx * row * ALONG, py + ry * side * out + fy * row * ALONG })
        end
        return spots, px, py, pz
    end
    function Trouble.ambush(gang, x, y, z)
        if cast == nil or crew ~= nil then
            return 0
        end
        if gang == nil then
            -- robbers, on nobody's ground: a few of them, around the spot of the deal, who give up like any crew
            return send("ambush", "robbers", x, y, z or 0, nil, AMBUSH_RING, math.random(AMBUSH[1], AMBUSH[2]))
        end
        local spots, px, py, pz = flanks(hunters_for(heat[gang.id] or 0))
        if spots == nil then
            return 0
        end
        local n = send("ambush", gang.name, px, py, pz or z or 0, GANG_MODELS[gang.id], AMBUSH_RING, #spots, spots)
        if n > 0 and crew ~= nil then
            -- they hunt him; and the gang's people around join in, now and for a while (see Trouble.tick)
            crew.hunt, crew.far = true, 0
            crew.gang, crew.rallyFor, crew.rallyIn, crew.rallied, crew.joined = gang.id, RALLY_FOR, 0, {}, 0
        end
        return n
    end
    -- the player died: the ones who hunted him have what they came for
    function Trouble.player_died()
        if crew ~= nil and crew.hunt then
            log("hunt / " .. crew.name .. " / the player is dead: they leave")
            for _, ped in ipairs(crew.peds) do
                pcall(function()
                    cast:delete(ped)
                end)
            end
            crew = nil
        end
    end

    local function put_away()
        if crew ~= nil then
            for _, ped in ipairs(crew.peds) do
                pcall(function()
                    cast:delete(ped)
                end)
            end
            log("crew / " .. crew.name .. " / put away")
            crew = nil
        end
    end

    function Trouble.tick(dt, x, y, z, busy)
        if cast == nil then
            return nil
        end
        cast:tick(dt)
        patrols_tick(dt, x, y)
        for _, r in ipairs(owed) do
            r.left = math.max(0, r.left - dt)
        end
        -- the heat with the gangs cools down
        coolIn -= dt
        if coolIn <= 0 then
            coolIn = COOL
            local any = false
            for id, h in pairs(heat) do
                if h > 0 then
                    heat[id] = h - 1
                    any = true
                end
            end
            if any then
                save_heat()
            end
        end
        saveIn -= dt
        if saveIn <= 0 and #owed > 0 then
            saveIn = 30
            save()
        end
        -- an ambush by a gang: its people around the player turn on him too
        if crew ~= nil and crew.gang ~= nil and crew.rallyFor > 0 and x ~= nil then
            crew.rallyFor -= dt
            crew.rallyIn -= dt
            if crew.rallyIn <= 0 then
                crew.rallyIn = RALLY_EVERY
                for _, ped in ipairs(crew.peds) do
                    crew.rallied[ped] = true -- the crew itself is after him already
                end
                local n = rally(crew.gang, x, y, z or 0, crew.rallied)
                if n == nil then
                    crew.rallyFor = 0
                    log("rally / " .. crew.name .. " / the game does not say who is around")
                elseif n > 0 then
                    crew.joined += n
                    log(string.format("rally / %s / %d of their people nearby joined in (%d so far)", crew.name, n, crew.joined))
                end
            end
        end
        if crew ~= nil then
            crew.age += dt
            crew.wait = (crew.wait or 0) - dt
            if crew.wait <= 0 and crew.pending <= 0 then
                crew.wait = 2
                local up, far = 0, true
                for _, ped in ipairs(crew.peds) do
                    if alive(ped) then
                        up += 1
                        local ok, px, py = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
                        if x == nil or not ok or type(px) ~= "number" or math.sqrt((px - x) ^ 2 + (py - y) ^ 2) < GONE then
                            far = false
                        end
                    end
                end
                if crew.hunt then
                    -- A gang's ambush. All dead: it is over, and a coin says what the
                    -- gang makes of it. Out of their reach for a while: they are on
                    -- him again, as many as are left. Nothing else ends it.
                    if up == 0 then
                        local id, name = crew.gang, crew.name
                        put_away()
                        local before = heat[id] or 0
                        local down = if Trouble.coin ~= nil then Trouble.coin else math.random() < 0.5
                        heat[id] = math.clamp(before + (if down then -WON_DOWN else WON_UP), 0, 100)
                        save_heat()
                        log(string.format("hunt / %s / all dead / heat %d to %d", name, before, heat[id]))
                        return "cleared", name, down, heat[id]
                    elseif crew.age > HUNT_LONGEST then
                        log("hunt / " .. crew.name .. " / given up after " .. HUNT_LONGEST .. " s")
                        put_away()
                    elseif far and x ~= nil then
                        crew.far += 2
                        if crew.far >= CAUGHT_UP then
                            local keep = { gang = crew.gang, name = crew.name, age = crew.age, rallied = crew.rallied, joined = crew.joined, rallyFor = crew.rallyFor }
                            for _, ped in ipairs(crew.peds) do
                                pcall(function()
                                    cast:delete(ped)
                                end)
                            end
                            crew = nil
                            local spots, px, py, pz = flanks(up)
                            local n = if spots then send("ambush", keep.name, px, py, pz or 0, GANG_MODELS[keep.gang], AMBUSH_RING, #spots, spots) else 0
                            if n > 0 and crew ~= nil then
                                crew.hunt, crew.far, crew.age = true, 0, keep.age
                                crew.gang, crew.rallyFor, crew.rallyIn, crew.rallied, crew.joined = keep.gang, keep.rallyFor, 0, keep.rallied, keep.joined
                                log(string.format("hunt / %s / %d of them caught up with the player", keep.name, n))
                                return "caught", keep.name, n
                            end
                            log("hunt / " .. keep.name .. " / they lost him (nowhere to stand around him)")
                        end
                    else
                        crew.far = 0
                    end
                -- all dead (their bodies stay a minute), all left far behind, or it lasted long enough
                elseif (up == 0 and crew.age > 60) or (up > 0 and far) or crew.age > LAST then
                    put_away()
                end
            end
            return nil
        end
        -- nobody is out: the first who is due comes, when the player is in the game
        if x == nil or busy then
            return nil
        end
        for i, r in ipairs(owed) do
            if r.left <= 0 then
                r.wait = (r.wait or 0) - dt
                if r.wait <= 0 then
                    local n = send("revenge", r.name, x, y, z or 0, nil, RING, 1 + math.random(CREW[1], CREW[2]))
                    if n > 0 then
                        table.remove(owed, i)
                        save()
                        return "attack", r.name, n - 1
                    end
                    r.wait = 5
                end
                return nil
            end
        end
        return nil
    end

    function Trouble.reset()
        for i = #owed, 1, -1 do
            table.remove(owed, i)
        end
        save()
        put_away()
        patrols_away()
        for id in pairs(heat) do
            heat[id] = nil
        end
        save_heat()
    end

    return Trouble
end
