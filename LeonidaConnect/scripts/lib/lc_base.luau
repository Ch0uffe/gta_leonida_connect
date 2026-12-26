-- Leonida Connect: the base (`scripts/lib/lc_base.luau`)
--
-- The game's side of a captured place. GTA VI keeps every gang hideout as a
-- "compound": once the player clears one, the game marks it "gang temporarily
-- disbanded" (state flag 10) and starts two timers, after which the gang comes
-- back. Holding a base means pushing those timers away again and again, so the
-- gang never returns; releasing it runs the game's own reactivation steps.
-- The natives and their signatures are the ones the Hideout Cooldown Reset
-- script uses on build 1.0.2.1.
--
--   local Base = require("lc_base")(vise, log)
--   Base.compound_at(x, y, z, px, py, pz) -> hash?, reason?
--   Base.cleared(hash) -> boolean?        Base.hold(hash) -> boolean
--   Base.release(hash) -> boolean         Base.load() / Base.save(record?)
--   Base.load_stash() -> { [drug id] = quantity }   Base.save_stash(stash)

return function(vise, log)
    local Base = {}

    local FLAG_DISBANDED = 10
    local REASON = 0x77E1632D -- the game's reason hash for changing flag 10
    local SITE_RADIUS = 200.0 -- metres around a place to look for a hideout
    local WIDE_RADIUS = 500.0 -- second try, around the player
    local HOLD_REAL_MS = 24 * 3600 * 1000 -- real-time timer pushed 24 h away
    local HOLD_GAME_S = 30 * 24 * 3600 -- in-game timer pushed 30 game days away
    local MAX_I32 = 2147483647
    local HEADER, SITE_OFFSET, MAX_COMPOUNDS = 0x28, 0x28, 256

    local function call(name, sig, ...)
        return pcall(vise.native.call, name, sig, ...)
    end

    local function hex(n)
        return string.format("0x%08X", n)
    end
    Base.hex = hex

    -- Every compound of the game, read from the game's own list.
    local function list_compounds()
        local ok, ptr = call("MISC::_GET_ALL_TERRITORY_DATA", "->u64")
        if not ok or type(ptr) ~= "string" or ptr == "" or ptr == "0" or ptr == "0x0" or ptr == "0x0000000000000000" then
            return nil, "no territory list"
        end
        if type(vise.memory) ~= "table" or type(vise.memory.read) ~= "function" then
            return nil, "vise.memory.read missing"
        end
        local okH, head = pcall(vise.memory.read, ptr, HEADER)
        if not okH or head == nil or buffer.len(head) < HEADER then
            return nil, "list header unreadable"
        end
        local count, size = buffer.readu32(head, 0x08), buffer.readu32(head, 0x10)
        if size == 0 then
            size = 4
        end
        if size < 4 or size > 4096 or size % 4 ~= 0 then
            return nil, "odd list entry size " .. tostring(size)
        end
        local n = math.min(count, MAX_COMPOUNDS)
        if n == 0 then
            return {}, nil
        end
        local okD, data = pcall(vise.memory.read, ptr, HEADER + n * size)
        if not okD or data == nil or buffer.len(data) < HEADER + n * size then
            return nil, "list unreadable"
        end
        local out = {}
        for i = 0, n - 1 do
            local h = buffer.readu32(data, HEADER + i * size)
            if h ~= 0 then
                table.insert(out, h)
            end
        end
        return out, nil
    end

    -- Site hash -> compound hash, built once per session.
    local sites = nil
    local function site_map()
        if sites ~= nil then
            return sites, nil
        end
        local list, why = list_compounds()
        if list == nil then
            return nil, why
        end
        local map, count = {}, 0
        local buf = buffer.create(256)
        for _, compound in ipairs(list) do
            buffer.fill(buf, 0, 0, 256)
            local ok, got = call("MISC::_GET_METADATA_OF_COMPOUND", "u32,buf->b", compound, buf)
            if ok and got == true then
                local site = buffer.readu32(buf, SITE_OFFSET)
                if site ~= 0 then
                    map[site] = compound
                    count += 1
                end
            end
        end
        if count == 0 then
            return nil, "no hideout could be read (" .. #list .. " compounds)"
        end
        sites = map
        log(string.format("hideouts / %d compounds / %d with a site", #list, count))
        return sites, nil
    end

    local function nearest_site(x, y, z, radius)
        local ok, site = call("SCRIPT::_GET_NEAREST_ROBBERY_SITE", "v3,f32,b,b->u32", x, y, z, radius, false, false)
        if ok and type(site) == "number" and site ~= 0 then
            return site
        end
        return nil
    end

    -- The hideouts the game has loaded around the player right now, as
    -- { site, compound } pairs. The game's "nearest site" call skips sites in
    -- some states, so this list is the second way to find a hideout.
    local function loaded_hideouts(map)
        local out = {}
        local ok, count = call("SCRIPT::_GET_LOADED_ROBBERY_SITE_COUNT", "->i32")
        if not ok or type(count) ~= "number" then
            return out, 0
        end
        local buf = buffer.create(256)
        for i = 0, math.min(count, 32) - 1 do
            buffer.fill(buf, 0, 0, 256)
            local okI, got = call("SCRIPT::_GET_LOADED_ROBBERY_SITE_INFO", "i32,sbuf->b", i, buf)
            if okI and got == true then
                local site = buffer.readu32(buf, 0x18)
                if site ~= 0 and map[site] ~= nil then
                    table.insert(out, { site = site, compound = map[site] })
                end
            end
        end
        return out, count
    end

    -- The compound of the hideout at a place. Returns the compound (or nil)
    -- and one line saying how it was found, for the log.
    function Base.compound_at(x, y, z, px, py, pz)
        local map, why = site_map()
        if map == nil then
            return nil, why
        end
        local site, how = nearest_site(x, y, z, SITE_RADIUS), "nearest to the place"
        if site == nil and px ~= nil then
            site, how = nearest_site(px, py, pz, SITE_RADIUS), "nearest to the player"
        end
        if site == nil and px ~= nil then
            site, how = nearest_site(px, py, pz, WIDE_RADIUS), "nearest to the player, wide"
        end
        if site ~= nil and map[site] ~= nil then
            return map[site], string.format("%s / site %s", how, hex(site))
        end
        local loaded, count = loaded_hideouts(map)
        local names = {}
        for _, h in ipairs(loaded) do
            table.insert(names, hex(h.compound))
        end
        local seen = string.format("%s / %d sites loaded / hideouts %s", if site then "site " .. hex(site) .. " has no compound" else "no site nearby",
            count, if #names > 0 then table.concat(names, " ") else "none")
        if #loaded == 1 then
            return loaded[1].compound, "only loaded hideout / " .. seen
        end
        return nil, seen
    end

    local function clock()
        local okT, timer = call("MISC::GET_GAME_TIMER", "->i32")
        local okB, base = call("CLOCK::_GET_SECONDS_SINCE_BASE_YEAR", "->i32")
        if okT and okB and type(timer) == "number" and type(base) == "number" then
            return timer, base
        end
        return nil, nil
    end

    -- true: the gang is out (disbanded, or its timer still runs). false: the
    -- gang holds the place. nil: the game did not answer.
    function Base.cleared(compound)
        local ok, flag = call("MISC::_IS_STATE_FLAG_OF_COMPOUND_SET", "u32,i32->b", compound, FLAG_DISBANDED)
        if not ok then
            return nil
        end
        if flag == true then
            return true
        end
        local timer = clock()
        local buf = buffer.create(16)
        local okC, has = call("MISC::_TRY_GET_COOLDOWN_EXPIRY_TIME", "u32,buf->b", compound, buf)
        if timer ~= nil and okC and has == true and buffer.readi32(buf, 0) > timer then
            return true
        end
        return false
    end

    -- Pushes both return timers far away. Only called on a cleared compound.
    function Base.hold(compound)
        local timer, base = clock()
        if timer == nil then
            return false
        end
        local real = math.min(timer + HOLD_REAL_MS, MAX_I32)
        local game = math.min(base + HOLD_GAME_S, MAX_I32)
        local ok1 = call("MISC::_SET_COOLDOWN_EXPIRY_TIME", "u32,i32->", compound, real)
        local ok2 = call("MISC::_SET_RECOVERY_TIME_OF_COMPOUND", "u32,i32->", compound, game)
        local okR, reset = call("MISC::_GET_RESET_TIME_OF_COMPOUND", "u32->i32", compound)
        if okR and type(reset) == "number" and reset > 0 then
            call("MISC::_SET_SCHEDULED_RESET_TIME_OF_COMPOUND", "u32,i32->", compound, game)
        end
        return ok1 and ok2
    end

    -- Gives the place back: the game's reactivation steps, loot left as it is.
    function Base.release(compound)
        local timer = clock()
        if timer == nil then
            return false
        end
        call("MISC::_SET_COOLDOWN_EXPIRY_TIME", "u32,i32->", compound, timer)
        call("MISC::_SET_RECOVERY_TIME_OF_COMPOUND", "u32,i32->", compound, 0)
        call("MISC::_SET_SCHEDULED_RESET_TIME_OF_COMPOUND", "u32,i32->", compound, 0)
        local ok = call("MISC::_SET_STATE_FLAG_OF_COMPOUND", "u32,i32,b,u32->", compound, FLAG_DISBANDED, false, REASON)
        return ok
    end

    -- The saved base: { name = place name, compound = "0x..." or nil }.
    function Base.load()
        if type(vise.storage) ~= "table" or type(vise.storage.get) ~= "function" then
            return nil
        end
        local ok, v = pcall(vise.storage.get, "base")
        if ok and type(v) == "table" and type(v.name) == "string" then
            local k = v.keeper
            local keeper = if type(k) == "table" and type(k.x) == "number" and type(k.y) == "number" and type(k.z) == "number"
                then { x = k.x, y = k.y, z = k.z, heading = if type(k.heading) == "number" then k.heading else nil, exact = true }
                else nil
            return { name = v.name, compound = if type(v.compound) == "string" then tonumber(v.compound) else nil, keeper = keeper }
        end
        return nil
    end

    function Base.save(record)
        if type(vise.storage) ~= "table" or type(vise.storage.set) ~= "function" then
            log("storage missing, the base is not saved")
            return false
        end
        local k = if record then record.keeper else nil
        local data = if record
            then { name = record.name, compound = if record.compound then hex(record.compound) else nil,
                keeper = if k then { x = k.x, y = k.y, z = k.z, heading = k.heading } else nil }
            else { none = true }
        local ok, done = pcall(vise.storage.set, "base", data)
        if not ok or done ~= true then
            log("the base could not be saved. " .. tostring(done))
            return false
        end
        return true
    end

    -- The stash of the base: { [drug id] = quantity }.
    function Base.load_stash()
        if type(vise.storage) ~= "table" or type(vise.storage.get) ~= "function" then
            return {}
        end
        local ok, v = pcall(vise.storage.get, "stash")
        local out = {}
        if ok and type(v) == "table" then
            for id, n in pairs(v) do
                if type(id) == "string" and type(n) == "number" and n > 0 then
                    out[id] = math.floor(n)
                end
            end
        end
        return out
    end

    function Base.save_stash(stash)
        if type(vise.storage) ~= "table" or type(vise.storage.set) ~= "function" then
            return false
        end
        local ok, done = pcall(vise.storage.set, "stash", stash)
        return ok and done == true
    end

    return Base
end
