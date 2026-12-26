-- Leonida Connect: the stash houses (`scripts/lib/lc_houses.luau`)
--
-- The places where the stash can be reached. Each one the player owns has a
-- marker on the map and, once he is close, a locker standing there with the
-- game's own prompt ("STASH") on it: pressing it opens the Stash tab with
-- deposits and withdrawals. The locker is a prop of the game, put there by the
-- helper plugin (drug-inv.asi, its "PROP" requests): without the plugin there
-- is the prompt alone.
-- The stash itself is one inventory, shared by every house (leonida_connect.luau keeps it).
--
--   local Houses = require("lc_houses")(vise, log, joaat)
--   Houses.set(list)            the houses the player owns: { { id, name, x, y, z } }
--   Houses.tick(dt, x, y, z)    every tick; returns the id of the house whose prompt was pressed
--   Houses.locker(id)           x, y of the mod's own locker of that house, while it is out

return function(vise, log, joaat)
    local Houses = {}

    local NEAR, LEAVE = 60, 140 -- metres: the prompt is made, the prompt is put away
    local okP, Prompt = pcall(require, "prompt_helpers")
    if not okP then
        log("prompt_helpers missing, no stash house prompt. " .. tostring(Prompt))
    end

    local spots = {} -- [id] = { id, name, x, y, z, heading, exact, ground, blip, prompt, wait }
    -- The locker: prop_am_locker_02b, by its 64-bit model key (MurmurHash3 of
    -- the name), in one prop slot of the plugin. One locker at a time: the one
    -- of the house the player is at. Slot 7 is below the slots of the drops.
    local LOCKER, LOCKER_SLOT = "be5c4e13d5df45fe", 7
    local shown = nil -- id of the house whose locker is out
    local function locker_off(r)
        if shown == r.id then
            vise.log(string.format("drug_dealer: PROP D %d", LOCKER_SLOT))
            shown = nil
        end
    end
    local function locker_on(r)
        if shown ~= r.id then
            vise.log(string.format("drug_dealer: PROP S %d %s %.2f %.2f %.2f %.1f", LOCKER_SLOT, LOCKER, r.x, r.y, r.z, r.heading))
            shown = r.id
            log(string.format("stash house locker / %s / at %.1f %.1f %.1f, heading %.0f", r.name, r.x, r.y, r.z, r.heading))
        end
    end
    local think = 0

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
    local function unmark(r)
        if r.blip ~= nil then
            local b = buffer.create(4)
            buffer.writei32(b, 0, r.blip)
            pcall(vise.native.call, "MAP::REMOVE_BLIP", "buf->", b)
            r.blip = nil
        end
    end
    local function mark(r)
        unmark(r)
        local ok, id = pcall(vise.native.call, "MAP::BLIP_ADD_FOR_COORDS", "u32,v3->i32", joaat("blip_style_friendly"), r.x, r.y, r.z)
        if ok and type(id) == "number" and id ~= 0 then
            r.blip = id
            -- a padlock: the game's picture that is closest to a locker (0.38 had the warehouse)
            pcall(vise.native.call, "MAP::SET_BLIP_SPRITE", "i32,u32,b->", id, joaat("blip_lock"), true)
            local named = name_marker(id, r.name)
            log(string.format("stash house marker / %s / %.0f %.0f / name %s", r.name, r.x, r.y, if named then "set" else "not set"))
        end
    end
    local function unprompt(r)
        if r.prompt ~= nil and okP then
            pcall(Prompt.remove, r.prompt)
        end
        r.prompt = nil
    end

    function Houses.set(list)
        local keep = {}
        for _, h in ipairs(list) do
            keep[h.id] = true
            local r = spots[h.id]
            if r == nil or r.x0 ~= h.x or r.y0 ~= h.y or r.z0 ~= (h.z or 0) or r.heading ~= (h.heading or 0) then
                if r ~= nil then
                    unmark(r)
                    unprompt(r)
                    locker_off(r)
                end
                -- x0, y0: where the data says; x, y, z: on walkable ground, once the game has loaded it.
                -- `exact` (a spot the player set): x and y are kept, the ground under them is looked for.
                r = { id = h.id, name = h.name, x0 = h.x, y0 = h.y, x = h.x, y = h.y, z = h.z or 0, z0 = h.z or 0, heading = h.heading or 0, exact = h.exact == true, ground = h.ground == true, wait = 0 }
                spots[h.id] = r
                mark(r)
                log(string.format("stash house / %s / at %.0f %.0f", h.name, h.x, h.y))
            end
        end
        for id, r in pairs(spots) do
            if not keep[id] then
                unmark(r)
                unprompt(r)
                locker_off(r)
                spots[id] = nil
            end
        end
    end

    -- Where the mod's own locker of that house stands, while it is out
    function Houses.locker(id)
        local r = spots[id]
        if r ~= nil and shown == id then
            return r.x, r.y
        end
        return nil
    end

    function Houses.tick(dt, x, y, z)
        think -= dt
        if think <= 0 and x ~= nil then
            think = 0.5
            for _, r in pairs(spots) do
                local d = math.sqrt((r.x - x) ^ 2 + (r.y - y) ^ 2)
                r.wait = math.max(0, r.wait - 0.5)
                if d > LEAVE then
                    unprompt(r)
                    locker_off(r)
                elseif d <= NEAR and okP and r.wait <= 0 then
                    if not r.exact then
                        -- the spot of the data, put on ground a character can stand on
                        local ok, nx, ny, nz = pcall(vise.native.call, "PATH::_FIND_CLOSEST_NAVMESH_POINT", "v3,f32,i32->v3", r.x, r.y, z or r.z, 40.0, 3)
                        if ok and type(nx) == "number" and type(ny) == "number" and type(nz) == "number" and nx == nx and not (nx == 0 and ny == 0) then
                            r.x, r.y, r.z, r.exact, r.ground = nx, ny, nz, true, true
                            mark(r)
                            log(string.format("stash house spot / %s / walkable ground at %.1f %.1f %.1f", r.name, nx, ny, nz))
                        else
                            r.wait = 2
                        end
                    end
                    if r.exact and not r.ground then
                        -- a spot the player set is where he stood: its height is his, not the ground's
                        r.ground = true
                        local ok, _, _, nz = pcall(vise.native.call, "PATH::_FIND_CLOSEST_NAVMESH_POINT", "v3,f32,i32->v3", r.x, r.y, r.z, 3.0, 3)
                        if ok and type(nz) == "number" and nz == nz and nz ~= 0 and math.abs(nz - r.z) < 3 then
                            r.z = nz
                        else
                            r.z -= 1.0
                        end
                    end
                    if r.exact then
                        locker_on(r)
                    end
                    if r.exact and (r.prompt == nil or not Prompt.exists(r.prompt)) then
                        local id = Prompt.at(r.x, r.y, r.z + 1.0, "STASH")
                        r.prompt = id
                        if id == nil then
                            r.wait = 2
                        end
                    end
                end
            end
        end
        if okP then
            for id, r in pairs(spots) do
                if r.prompt ~= nil and Prompt.pressed(r.prompt) then
                    return id
                end
            end
        end
        return nil
    end

    return Houses
end
