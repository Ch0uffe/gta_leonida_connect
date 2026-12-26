-- Leonida Connect: the player's progress (`scripts/lib/lc_profile.luau`)
--
-- Progress is bought: each level has a price, opens drugs (their `unlock` in
-- lc_data.luau) and makes every buyer pay a little more. Kept in
-- VODKA\scripts\.data with the rest of the mod.
--
--   local Profile = require("lc_profile")(vise, log)
--   Profile.levels                  { { name, cost, bonus } }
--   Profile.sold(drug, grams, dollars)   a sale, for the figures
--   Profile.next() -> the level that can be bought, or nil;  Profile.buy() -> the new level
--   Profile.bonus() -> 0.06 for 6 % more
--   Profile.view() -> what the Profile tab shows

return function(vise, log)
    local Profile = {}

    -- name, the dollars earned from deals at which the level is reached (`cost`),
    -- what buyers pay on top. Levels are earned: every dollar a deal pays counts,
    -- whatever is done with the money afterwards.
    -- (1.0.3) Twenty levels, it was eight: the first sixteen cover the $200,000
    -- the old top level asked for, the last four are the long way to the top.
    -- Each level makes buyers pay 1 % more. A save from before keeps its
    -- earnings, and its level is the one those earnings give here.
    local LEVELS = {
        { name = "Corner Boy", cost = 0, bonus = 0.00 },
        { name = "Lookout", cost = 500, bonus = 0.01 },
        { name = "Runner", cost = 1200, bonus = 0.02 },
        { name = "Street Dealer", cost = 2200, bonus = 0.03 },
        { name = "Hustler", cost = 3500, bonus = 0.04 },
        { name = "Pusher", cost = 5500, bonus = 0.05 },
        { name = "Dealer", cost = 8000, bonus = 0.06 },
        { name = "Trapper", cost = 12000, bonus = 0.07 },
        { name = "Supplier", cost = 17000, bonus = 0.08 },
        { name = "Plug", cost = 25000, bonus = 0.09 },
        { name = "Distributor", cost = 35000, bonus = 0.10 },
        { name = "Trafficker", cost = 50000, bonus = 0.11 },
        { name = "Lieutenant", cost = 70000, bonus = 0.12 },
        { name = "Underboss", cost = 100000, bonus = 0.13 },
        { name = "Shot Caller", cost = 140000, bonus = 0.14 },
        { name = "Boss", cost = 200000, bonus = 0.15 },
        { name = "Baron", cost = 300000, bonus = 0.16 },
        { name = "Drug Lord", cost = 450000, bonus = 0.17 },
        { name = "Cartel Boss", cost = 700000, bonus = 0.18 },
        { name = "Kingpin", cost = 1000000, bonus = 0.19 },
    }
    Profile.levels = LEVELS

    local data = { level = 1, earned = 0, deals = 0, grams = 0, best = 0, by = {}, sellers = {}, houses = {}, slots = 1 }
    do
        local ok, v = pcall(function()
            return vise.storage.get("profile")
        end)
        if ok and type(v) == "table" then
            if type(v.level) == "number" then
                data.level = math.clamp(math.floor(v.level), 1, #LEVELS)
            end
            for _, k in ipairs({ "earned", "deals", "grams", "best" }) do
                if type(v[k]) == "number" and v[k] > 0 then
                    data[k] = math.floor(v[k])
                end
            end
            if type(v.slots) == "number" then
                data.slots = math.clamp(math.floor(v.slots), 1, 8)
            end
            if type(v.houses) == "table" then
                for id, yes in pairs(v.houses) do
                    if type(id) == "string" and yes == true then
                        data.houses[id] = true
                    end
                end
            end
            if type(v.sellers) == "table" then
                for id, yes in pairs(v.sellers) do
                    if type(id) == "string" and yes == true then
                        data.sellers[id] = true
                    end
                end
            end
            if type(v.by) == "table" then
                for id, n in pairs(v.by) do
                    if type(id) == "string" and type(n) == "number" and n > 0 then
                        data.by[id] = math.floor(n)
                    end
                end
            end
        end
    end

    local function save()
        pcall(function()
            vise.storage.set("profile", data)
        end)
    end

    function Profile.level()
        return data.level
    end

    function Profile.bonus()
        return LEVELS[data.level].bonus
    end

    -- The level that can be bought next, or nil at the top.
    function Profile.next()
        return LEVELS[data.level + 1]
    end

    -- The level that the dollars earned give.
    local function earned_level()
        local level = 1
        for i, l in ipairs(LEVELS) do
            if data.earned >= l.cost then
                level = i
            end
        end
        return level
    end
    -- (A level bought with an older version is kept, even above what was earned.)
    data.level = math.max(data.level, earned_level())

    -- The stash houses the player has bought.
    function Profile.has_house(id)
        return data.houses[id] == true
    end
    function Profile.buy_house(id)
        data.houses[id] = true
        save()
        log("stash house bought / " .. tostring(id))
    end
    function Profile.debug_houses(ids)
        data.houses = {}
        for _, id in ipairs(ids) do
            data.houses[id] = true
        end
        save()
    end

    -- The sellers the player has unlocked.
    function Profile.has_seller(id)
        return data.sellers[id] == true
    end

    function Profile.unlock_seller(id)
        data.sellers[id] = true
        save()
        log("seller unlocked / " .. tostring(id))
    end

    -- For the Debug tab. A level set by hand takes the earnings of that level
    -- with it, so that the way to the next one starts from there.
    function Profile.debug_level(n)
        data.level = math.clamp(math.floor(n), 1, #LEVELS)
        data.earned = LEVELS[data.level].cost
        save()
        return data.level
    end
    function Profile.debug_slots(n)
        data.slots = math.clamp(math.floor(n), 1, 8)
        save()
        return data.slots
    end
    function Profile.debug_sellers(ids)
        data.sellers = {}
        for _, id in ipairs(ids) do
            data.sellers[id] = true
        end
        save()
    end
    function Profile.debug_reset()
        data.level, data.earned, data.deals, data.grams, data.best, data.by, data.sellers, data.slots = 1, 0, 0, 0, 0, {}, {}, 1
        data.houses = {}
        save()
    end

    -- The order slots the player has: how many orders his board holds.
    function Profile.slots()
        return data.slots
    end

    function Profile.unlock_slot()
        data.slots += 1
        save()
        log(string.format("order slot %d unlocked", data.slots))
        return data.slots
    end

    -- A sale: the figures of the Profile tab.
    function Profile.sold(drug, grams, dollars)
        data.earned += dollars
        data.deals += 1
        data.grams += grams
        data.best = math.max(data.best, dollars)
        data.by[drug.id] = (data.by[drug.id] or 0) + dollars
        -- the level follows what was earned: the new level, if this sale reached one
        local was = data.level
        data.level = math.max(data.level, earned_level())
        save()
        if data.level > was then
            log(string.format("level %d / %s / reached with $%d earned", data.level, LEVELS[data.level].name, data.earned))
            return data.level
        end
        return nil
    end

    function Profile.view()
        local top, most = nil, 0
        for id, n in pairs(data.by) do
            if n > most then
                top, most = id, n
            end
        end
        return {
            level = data.level, name = LEVELS[data.level].name, bonus = LEVELS[data.level].bonus,
            earned = data.earned, deals = data.deals, grams = data.grams, best = data.best,
            next = LEVELS[data.level + 1], from = LEVELS[data.level].cost, top = top, topEarned = most, levels = LEVELS,
        }
    end

    return Profile
end
