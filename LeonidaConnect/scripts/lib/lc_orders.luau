-- Leonida Connect: the orders (`scripts/lib/lc_orders.luau`)
--
-- The board of the Orders tab: a few buyers who each want some grams of one
-- drug, at a price of their own. Small orders are close (1 to 2 km) and
-- common, big ones far (up to 5 km), rare and better paid; the player's level
-- brings more of the big ones. The player accepts
-- one; it then becomes the deal that lc_buyer runs. An order that nobody
-- took goes away after a while and another comes in. Kept in memory only.
--
--   local Orders = require("lc_orders")(log)
--   Orders.list                       the board: { id, who, drug, grams, rate, x, y, left }
--   Orders.tick(dt, drugs, level, spot, lines)   drugs: the ones unlocked; spot(from, to) -> x, y or nil, that far
--                                     from the player; lines: how many orders the board may hold (the slots the
--                                     player has unlocked, less the order he is dealing with)
--       wanted (optional): { [drug id] = true } for the drugs the player sells; an order drawn for
--       another drug does not come, so few wanted drugs, or rare ones, mean longer waits
--   Orders.max, Orders.cost(n)        the most slots there are, and what slot number n costs (nil: there is none)
--   Orders.take(id) -> the order, off the board
--   Orders.regular (optional, set by the owner): function(busy) -> the name of the customer who orders next, or nil;
--       and his level of loyalty { pay, size }: what he pays on top of the order's price, how much more he orders
--   Orders.known (optional): function(name) -> true for a customer; a new buyer never has a customer's name
--   Orders.hot (optional): function() -> x, y, the gang's name: a spot on a gang's turf close to the player, for a
--       turf order (order.hot is that name); Orders.hotChance: how often somebody new orders from there

return function(log)
    local Orders = {}

    local BOARD = 8 -- orders on the board, once every slot is unlocked (1.2.7: eight, there were five)
    -- What each slot costs. The first one is free; each further one costs more
    -- than the one before, in step with what the game's chapters let the
    -- player earn: the second within reach in the first chapter, the third and
    -- fourth in the second, the fifth once in Vice City; the last three are for
    -- a dealer who has made his money.
    local SLOTS = { 0, 1000, 4000, 10000, 25000, 50000, 100000, 200000 }
    Orders.max = BOARD
    function Orders.cost(n)
        return if n > 1 then SLOTS[n] else nil
    end
    local LIFE = { 600, 1200 } -- seconds an order waits, from and to
    local MISS = { 8, 20 } -- seconds before the next try, after a buyer who wanted a drug the player does not sell
    local NAMES = { "Marcus", "Dre", "Tony", "Jay", "Kyle", "Rico", "Eddie", "Travis", "Nico", "Benny", "Tasha", "Mia",
        "Carmen", "Jade", "Kayla", "Roxy", "Dee", "Lexi", "Omar", "Danny", "Ray", "Shay", "Bri", "Nia", "Gabi" }

    local list = {}
    Orders.list = list
    local nextId, wait = 1, 0

    local function between(range)
        return range[1] + math.random() * (range[2] - range[1])
    end

    -- Three kinds of orders. A small one is close and common; a big one is far
    -- and rare, and pays better. The player's level makes the better kinds
    -- more likely (the weights below grow with it) and every order larger.
    --   grams: from, to (in steps of 5, before the level's share)
    --   far: metres from the player, from and to
    --   rates: what is paid, as shares of the market price
    --   weight: chances at level 1, and what each further level adds
    local KINDS = {
        { name = "small", grams = { 5, 15 }, far = { 500, 1500 }, rates = { 0.80, 0.90, 0.95, 1.00, 1.05 }, weight = 70, more = 0 },
        { name = "medium", grams = { 20, 40 }, far = { 1500, 3000 }, rates = { 0.95, 1.00, 1.05, 1.10, 1.20 }, weight = 25, more = 6 },
        { name = "large", grams = { 50, 100 }, far = { 3000, 5000 }, rates = { 1.10, 1.15, 1.25, 1.40 }, weight = 5, more = 7 },
    }
    Orders.kinds = KINDS

    -- (1.0.3) What a level does to the orders was written for eight levels. With
    -- twenty, the same effects are spread over all of them: `rank` is where a
    -- level stands on the old scale, 1 at the first level and 8 at the last.
    Orders.levels = 20
    local function rank(level)
        return 1 + (math.clamp(level, 1, Orders.levels) - 1) * 7 / math.max(1, Orders.levels - 1)
    end
    local function pick_kind(level)
        local total = 0
        for _, k in ipairs(KINDS) do
            total += k.weight + k.more * (rank(level) - 1)
        end
        local roll = math.random() * total
        for _, k in ipairs(KINDS) do
            roll -= k.weight + k.more * (rank(level) - 1)
            if roll <= 0 then
                return k
            end
        end
        return KINDS[1]
    end

    -- Which drug an order is for. Cheap drugs (the first value tiers) are what
    -- low-level buyers ask for; each level makes the dearer tiers more likely,
    -- until all five are about as common at the top level.
    --   VALUE[tier] = { chances at level 1, what each further level adds }
    local VALUE = { { 60, 0 }, { 25, 3 }, { 10, 5 }, { 4, 6 }, { 1, 6 } }
    Orders.value = VALUE
    local function pick_drug(drugs, level)
        local total, weights = 0, {}
        for i, d in ipairs(drugs) do
            local v = VALUE[math.clamp(d.tier or 1, 1, #VALUE)]
            weights[i] = v[1] + v[2] * (rank(level) - 1)
            total += weights[i]
        end
        local roll = math.random() * total
        for i, d in ipairs(drugs) do
            roll -= weights[i]
            if roll <= 0 then
                return d
            end
        end
        return drugs[#drugs]
    end

    local NEAR = { 8, 4000 } -- from that level, no order further than that many metres
    Orders.near = NEAR
    local REGULAR_FROM, REGULAR_MOST = 300, 1500 -- metres from the player to a customer's buyer
    Orders.regularFar = { REGULAR_FROM, REGULAR_MOST }
    local HOT_RATES = { 1.25, 1.30, 1.40, 1.50 } -- what a buyer on a gang's turf pays, of the market price
    Orders.farScale = 1 -- the share of its distance a new buyer waits at (the Close to Home perk)
    Orders.hotChance = 0.15 -- chances that somebody new orders from a gang's turf, when one is close
    Orders.hotRates = HOT_RATES
    local GROW = 0.15 -- what each level adds to the size of an order
    local SIZE = { 1, 0.8, 0.5, 0.3, 0.2 } -- the share of that size a buyer wants, by the drug's value tier
    Orders.grow, Orders.size = GROW, SIZE
    local function make(drugs, level, spot, wanted)
        if #drugs == 0 then
            return nil
        end
        local kind = pick_kind(level)
        -- Who orders. A customer of the player, if the owner names one
        -- (Orders.regular); else somebody new, who is none of his customers
        -- (Orders.known) and has no order on the board.
        local busy = {}
        for _, o in ipairs(list) do
            busy[o.who] = true
        end
        local who, loyal = nil, nil
        if Orders.regular then
            who, loyal = Orders.regular(busy)
        end
        local regular = who ~= nil
        if who == nil then
            who = NAMES[math.random(#NAMES)]
            if busy[who] or (Orders.known ~= nil and Orders.known(who)) then
                return nil -- one order a buyer: another try next time
            end
        end
        -- From level NEAR_FROM on the deals are in Vice City, where the way to a
        -- buyer is far longer than the straight line: no order further than
        -- NEAR_MOST metres as the crow flies.
        local from, to = kind.far[1], kind.far[2]
        if level >= NEAR[1] and to > NEAR[2] then
            to = NEAR[2]
            from = math.min(from, to - 1500)
        end
        -- (1.0.3) The Close to Home perk: somebody new waits closer (Orders.farScale,
        -- set by the owner), never nearer than a customer does.
        if Orders.farScale ~= 1 then
            to = math.max(REGULAR_FROM + 200, to * Orders.farScale)
            from = math.clamp(from * Orders.farScale, REGULAR_FROM, to - 200)
        end
        -- (1.0.2) A customer knows where the player is: he waits within
        -- REGULAR_MOST metres, whatever the size of his order.
        if regular then
            from, to = REGULAR_FROM, REGULAR_MOST
        end
        -- (1.0.2) A turf order: somebody new who waits on a gang's turf close
        -- to the player (Orders.hot finds the spot) and pays well. Only if
        -- there is such a turf nearby.
        local x, y, hot = nil, nil, nil
        if not regular and Orders.hot ~= nil and math.random() < Orders.hotChance then
            x, y, hot = Orders.hot()
        end
        if x == nil then
            hot = nil
            x, y = spot(from, to)
        end
        if x == nil then
            return nil
        end
        -- The buyer wants one of the drugs the player could have. If the player
        -- does not sell that one, the buyer goes elsewhere.
        local drug = pick_drug(drugs, level)
        if wanted ~= nil and not wanted[drug.id] then
            return nil, true
        end
        -- Every order grows with the level, by GROW of the first level's size for
        -- each one (0.47: 15 %, it was 50 %). And the dearer the drug, the less of
        -- it one buyer wants (SIZE, by value tier): nobody orders cocaine by the
        -- hundreds of grams. Together they keep one order's profit in step with
        -- what the unlocks cost.
        local share = (1 + GROW * (rank(level) - 1)) * SIZE[math.clamp(drug.tier or 1, 1, #SIZE)]
        -- (1.0.5) a customer orders more as his loyalty grows
        share *= if loyal then loyal.size or 1 else 1
        local grams = 5 * math.random(kind.grams[1] / 5, kind.grams[2] / 5)
        grams = math.max(5, 5 * math.floor(grams * share / 5 + 0.5))
        local order = { id = nextId, who = who, drug = drug, grams = grams, kind = kind.name, hot = hot,
            factor = (if hot then HOT_RATES[math.random(#HOT_RATES)] else kind.rates[math.random(#kind.rates)]) + (if loyal then loyal.pay or 0 else 0), x = x, y = y, left = between(LIFE), customer = regular or nil }
        nextId += 1
        log(string.format("order / %s / %s / %dg of %s / x%.2f / at %.0f %.0f", kind.name, who, grams, drug.name, order.factor, x, y))
        return order
    end

    function Orders.tick(dt, drugs, level, spot, lines, wanted)
        local room = math.clamp(if type(lines) == "number" then lines else BOARD, 0, BOARD)
        for i = #list, 1, -1 do
            local o = list[i]
            if not o.marked then -- an order the player put a marker on waits for him
                o.left -= dt
            end
            if o.left <= 0 then
                table.remove(list, i)
            end
        end
        wait -= dt
        if #list < room and wait <= 0 then
            local order, missed = make(drugs, level, spot, wanted)
            if order ~= nil then
                table.insert(list, order)
            end
            -- when a line comes is the owner's business (`lines`: one wait per
            -- slot); a buyer who wanted something else costs a short wait
            wait = if missed then between(MISS) else 0.5
        end
    end

    -- The orders for a drug leave the board (the player stopped selling it).
    function Orders.drop(drugId)
        for i = #list, 1, -1 do
            if list[i].drug.id == drugId then
                table.remove(list, i)
            end
        end
    end

    function Orders.take(id)
        for i, o in ipairs(list) do
            if o.id == id then
                table.remove(list, i)
                return o
            end
        end
        return nil
    end

    return Orders
end
