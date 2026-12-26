-- Leonida Connect: the perks (`scripts/lib/lc_perks.luau`)
--
-- What the money of the deals buys once the sellers come with the levels:
-- upgrades in three ranks, each rank dearer than the last and open from a
-- level of the dealer. The ranks owned are kept with the rest of the mod's data.
-- This file only knows what is owned and what a rank is worth; what the worth
-- does is in the files it is used in.
--
--   local Perks = require("lc_perks")(vise, log)
--   Perks.list                       the perks, in the order of the tab
--   Perks.rank(id) -> 0 to 3         the rank owned
--   Perks.value(id) -> number        what the rank owned is worth (the perk's `base` at rank 0)
--   Perks.next(id) -> { cost, level, value, text } or nil at the top rank
--   Perks.buy(id) -> the new rank    (the owner has checked level and money)
--   Perks.view(level) -> the list for the screen
--   Perks.set(id, rank) (Debug)      Perks.reset()

return function(vise, log)
    local Perks = {}


    -- `costs`: the dollars each rank costs (1.0.6: each perk has its own prices,
    -- the ones that open late are dearer from their first rank).
    -- `levels`: the dealer's level from which each rank can be bought. The perks
    -- do not all open together (1.0.4): the ones that weigh most on the money and
    -- on the risks come late. They are listed in the order they open.
    -- `base`: what the perk is worth when none of its ranks is owned.
    -- `ranks`: what each rank is worth, and how the screen says it.
    local LIST = {
        { id = "word", name = "Word of Mouth", kind = "Business", base = 1, levels = { 3, 7, 12 }, costs = { 5000, 10000, 20000 },
          text = "People talk about your product. An empty order slot waits less for its next order.",
          ranks = { { 0.85, "Orders come 15% sooner" }, { 0.70, "Orders come 30% sooner" }, { 0.55, "Orders come 45% sooner" } } },
        { id = "home", name = "Close to Home", kind = "Business", base = 1, levels = { 4, 9, 14 }, costs = { 5000, 10000, 20000 },
          text = "Buyers come to your side of town. New orders are closer to you, whatever their size.",
          ranks = { { 0.85, "Orders are 15% closer to you" }, { 0.70, "Orders are 30% closer to you" }, { 0.55, "Orders are 45% closer to you" } } },
        { id = "pockets", name = "Hidden Pockets", kind = "Survival", base = 0, levels = { 6, 11, 16 }, costs = { 5000, 25000, 100000 },
          text = "Not everything is where they look. When you die, you keep a part of what you carried.",
          ranks = { { 0.25, "Keep 25% of what you carry" }, { 0.50, "Keep half of what you carry" }, { 0.75, "Keep 75% of what you carry" } } },
        { id = "diplomacy", name = "Street Diplomacy", kind = "Discretion", base = 1, levels = { 8, 12, 16 }, costs = { 5000, 25000, 100000 },
          text = "A word here, an envelope there. A deal on a gang's turf raises your heat with it less.",
          ranks = { { 0.80, "20% less heat from a deal" }, { 0.60, "40% less heat from a deal" }, { 0.40, "60% less heat from a deal" } } },
        { id = "radar", name = "Police Radar", kind = "Discretion", base = 0, levels = { 9, 13, 17 }, costs = { 20000, 50000, 100000 },
          text = "A scanner, and a feel for where the patrols are. You know how closely the police watch the place of an order.",
          ranks = { { 1, "An order shows how watched its area is: low, medium or high" }, { 2, "An order shows its exact chance of being seen" },
              { 3, "And the police see 30% fewer of your deals" } } },
        { id = "talker", name = "Smooth Talker", kind = "Business", base = 0, levels = { 10, 14, 18 }, costs = { 10000, 30000, 60000 },
          text = "You know what your product is worth, and how to say it. Every buyer pays more.",
          ranks = { { 0.03, "Buyers pay 3% more" }, { 0.06, "Buyers pay 6% more" }, { 0.10, "Buyers pay 10% more" } } },
        { id = "sense", name = "Sixth Sense", kind = "Survival", base = 0, levels = { 12, 15, 18 }, costs = { 20000, 50000, 100000 },
          text = "Some deals smell wrong. You learn to tell before you go, and then to walk away in time.",
          ranks = { { 1, "An order shows its trap risk: low, medium or high" }, { 2, "An order shows its exact trap risk" },
              { 3, "And you walk away from half of the traps" } } },
        { id = "drop", name = "Dead Drop", kind = "Business", base = 0, levels = { 14, 16, 18 }, costs = { 30000, 60000, 100000 },
          text = "Your customers know your lockers. When the stash holds a whole order of theirs, you can send them to pick it up at a locker, for 75% of its price.",
          ranks = { { 1800, "A locker serves one pickup every 30 minutes" }, { 1200, "A locker serves one pickup every 20 minutes" },
              { 720, "A locker serves one pickup every 12 minutes" } } },
    }
    Perks.list = LIST
    Perks.dodge = 0.5 -- Sixth Sense III: chances to walk away from a trap
    Perks.unseen = 0.7 -- Police Radar III: the share of the deals the police still see
    Perks.dropShare = 0.75 -- Dead Drop: the share of an order's price a customer pays at a locker

    local owned = {} -- { [perk id] = rank }
    local function save()
        pcall(function()
            vise.storage.set("perks", owned)
        end)
    end
    local function perk(id)
        for _, p in ipairs(LIST) do
            if p.id == id then
                return p
            end
        end
        return nil
    end
    do
        local ok, v = pcall(function()
            return vise.storage.get("perks")
        end)
        if ok and type(v) == "table" then
            for id, rank in pairs(v) do
                -- (1.0.6: Low Profile became Police Radar; the ranks paid for are kept)
                if id == "low" then
                    id = "radar"
                end
                local p = if type(id) == "string" then perk(id) else nil
                if p ~= nil and type(rank) == "number" then
                    owned[id] = math.clamp(math.floor(rank), 0, #p.ranks)
                end
            end
        end
    end

    function Perks.rank(id)
        return owned[id] or 0
    end

    function Perks.value(id)
        local p = perk(id)
        if p == nil then
            return 0
        end
        local r = p.ranks[owned[id] or 0]
        return if r then r[1] else p.base
    end

    function Perks.next(id)
        local p = perk(id)
        local n = (owned[id] or 0) + 1
        if p == nil or p.ranks[n] == nil then
            return nil
        end
        return { rank = n, cost = p.costs[n], level = p.levels[n], value = p.ranks[n][1], text = p.ranks[n][2] }
    end

    function Perks.buy(id)
        local nxt = Perks.next(id)
        if nxt == nil then
            return nil
        end
        owned[id] = nxt.rank
        save()
        log(string.format("perk / %s / rank %d", id, nxt.rank))
        return nxt.rank
    end

    function Perks.view(level)
        local out = {}
        for _, p in ipairs(LIST) do
            local rank = owned[p.id] or 0
            local ranks = {}
            for i, r in ipairs(p.ranks) do
                table.insert(ranks, { text = r[2], cost = p.costs[i], level = p.levels[i], owned = i <= rank })
            end
            local nxt = Perks.next(p.id)
            table.insert(out, { id = p.id, name = p.name, kind = p.kind, text = p.text, rank = rank, top = #p.ranks, ranks = ranks,
                cost = if nxt then nxt.cost else nil, needs = if nxt then nxt.level else nil,
                locked = nxt ~= nil and (level or 1) < nxt.level })
        end
        return out
    end

    function Perks.set(id, rank)
        local p = perk(id)
        if p ~= nil then
            owned[id] = math.clamp(math.floor(rank), 0, #p.ranks)
            save()
        end
    end

    function Perks.reset()
        table.clear(owned)
        save()
    end

    return Perks
end
