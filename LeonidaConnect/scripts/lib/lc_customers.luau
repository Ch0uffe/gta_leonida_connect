-- Leonida Connect: the customers (`scripts/lib/lc_customers.luau`)
--
-- Most buyers order once and are gone. Now and then one comes back: after a
-- deal he may become a customer, kept with the rest of the mod's data. A
-- customer has points that say how hooked he is on the player: a full order
-- delivered adds some, an order delivered short takes more away, and at zero he
-- is gone. The more points the customers have, the more often the next order
-- on the board is one of theirs.
--
--   local Customers = require("lc_customers")(vise, log)
--   Customers.list                      { { name, points, deals, grams, spent, short, drugs, lastDrug, lastGrams } }
--   Customers.is(name) -> the customer or nil
--   Customers.deal(name, drug, sold, asked, dollars) -> what happened, the customer
--       "new" he became a customer, "up" points gained, "down" points lost,
--       "left" he is gone, nil: a buyer who came once
--   Customers.pick(busy) -> name or nil  the customer who places the next order;
--       busy: { [name] = true } for those who have an order on the board
--   Customers.level(points) -> index, name   Customers.levels
--   Customers.view() -> the list for the screen, the most hooked first
--   Customers.remove(name) -> true      the player removes the contact (no revenge)
--   Customers.add(name, points) -> true (Debug)   Customers.reset()

return function(vise, log)
    local Customers = {}

    local MOST = 8 -- customers kept
    local JOIN = 0.25 -- chances that a buyer who got his full order comes back
    local START = 20 -- points of a new customer (1.0.2: it was 10, and one order delivered short lost him)
    local FULL, SHORT = 10, -15 -- a full order delivered; an order delivered short
    local PICKUP = 5 -- an order picked up at a locker
    local TOP = 100
    -- chances that the next order is a customer's: what each customer's level
    -- adds (`often`, below), never more than MOST_OFTEN. One Loyal customer: one
    -- order in ten; four Hooked ones: six in ten.
    local MOST_OFTEN = 0.6
    -- (1.0.5) The four levels of loyalty, and what each one is worth:
    --   often: what a customer of that level adds to the chances that the next
    --          order is a customer's (all of them together: MOST_OFTEN at most)
    --   pay:   what he pays on top of his order's price
    --   size:  how much more he orders
    Customers.levels = {
        { from = 0, name = "New", often = 0.03, pay = 0, size = 1 },
        { from = 25, name = "Regular", often = 0.06, pay = 0.05, size = 1.25 },
        { from = 50, name = "Loyal", often = 0.10, pay = 0.10, size = 1.5 },
        { from = 75, name = "Hooked", often = 0.15, pay = 0.15, size = 2 },
    }
    Customers.top = TOP
    Customers.join = JOIN

    local list = {}
    Customers.list = list

    local function save()
        pcall(function()
            vise.storage.set("customers", list)
        end)
    end
    do
        local ok, v = pcall(function()
            return vise.storage.get("customers")
        end)
        if ok and type(v) == "table" then
            for _, c in ipairs(v) do
                if type(c) == "table" and type(c.name) == "string" and type(c.points) == "number" and #list < MOST then
                    table.insert(list, {
                        name = c.name, points = math.clamp(c.points, 1, TOP),
                        deals = if type(c.deals) == "number" then c.deals else 0,
                        grams = if type(c.grams) == "number" then c.grams else 0,
                        spent = if type(c.spent) == "number" then c.spent else 0,
                        short = if type(c.short) == "number" then c.short else 0,
                        drugs = if type(c.drugs) == "table" then c.drugs else {},
                        lastDrug = if type(c.lastDrug) == "string" then c.lastDrug else nil,
                        lastGrams = if type(c.lastGrams) == "number" then c.lastGrams else nil,
                    })
                end
            end
        end
    end

    function Customers.level(points)
        local at = 1
        for i, l in ipairs(Customers.levels) do
            if points >= l.from then
                at = i
            end
        end
        return at, Customers.levels[at].name
    end

    function Customers.is(name)
        for _, c in ipairs(list) do
            if c.name == name then
                return c
            end
        end
        return nil
    end

    function Customers.deal(name, drug, sold, asked, dollars)
        local full = sold >= asked
        local c = Customers.is(name)
        local what = nil
        if c == nil then
            -- a buyer who came once: he may come back, if he got all he asked for
            if not full or #list >= MOST or math.random() >= Customers.join then
                return nil, nil
            end
            c = { name = name, points = START, deals = 0, grams = 0, spent = 0, short = 0, drugs = {} }
            table.insert(list, c)
            what = "new"
        else
            c.points = math.clamp(c.points + (if full then FULL else SHORT), 0, TOP)
            what = if full then "up" else "down"
        end
        c.deals += 1
        c.grams += sold
        c.spent += dollars
        if not full then
            c.short += 1
        end
        c.drugs[drug.id] = (c.drugs[drug.id] or 0) + sold
        c.lastDrug, c.lastGrams = drug.name, sold
        if c.points <= 0 then
            table.remove(list, table.find(list, c))
            what = "left"
        end
        save()
        log(string.format("customer / %s / %s / %d points / %d deals", name, what, c.points, c.deals))
        return what, c
    end

    -- -> the name of the customer who orders next, and his level ({ pay, size, name }); or nil
    function Customers.pick(busy)
        local total, free = 0, {}
        local function often(c)
            return Customers.levels[(Customers.level(c.points))].often
        end
        for _, c in ipairs(list) do
            total += often(c)
            if not (busy and busy[c.name]) then
                table.insert(free, c)
            end
        end
        if #free == 0 or math.random() >= math.min(MOST_OFTEN, total) then
            return nil
        end
        local sum = 0
        for _, c in ipairs(free) do
            sum += often(c)
        end
        local roll = math.random() * sum
        local picked = free[#free]
        for _, c in ipairs(free) do
            roll -= often(c)
            if roll <= 0 then
                picked = c
                break
            end
        end
        return picked.name, Customers.levels[(Customers.level(picked.points))]
    end

    function Customers.view()
        local out = {}
        for _, c in ipairs(list) do
            local index, level = Customers.level(c.points)
            local best, most = nil, 0
            for id, g in pairs(c.drugs) do
                if g > most then
                    best, most = id, g
                end
            end
            local nextAt = if Customers.levels[index + 1] then Customers.levels[index + 1].from else nil
            local now, nxt = Customers.levels[index], Customers.levels[index + 1]
            table.insert(out, {
                name = c.name, points = c.points, top = TOP, level = level, index = index, nextAt = nextAt,
                nextName = if Customers.levels[index + 1] then Customers.levels[index + 1].name else nil,
                deals = c.deals, grams = c.grams, spent = c.spent, short = c.short, favourite = best,
                lastDrug = c.lastDrug, lastGrams = c.lastGrams,
                pay = now.pay, size = now.size, nextPay = if nxt then nxt.pay else nil, nextSize = if nxt then nxt.size else nil,
            })
        end
        table.sort(out, function(a, b)
            if a.points ~= b.points then
                return a.points > b.points
            end
            return a.name < b.name
        end)
        return out
    end

    -- (Debug) somebody becomes a customer at once
    function Customers.add(name, points)
        if #list >= MOST or Customers.is(name) ~= nil then
            return false
        end
        table.insert(list, { name = name, points = math.clamp(points, 1, TOP), deals = 0, grams = 0, spent = 0, short = 0, drugs = {} })
        save()
        return true
    end

    -- (1.0.7) A customer picked his order up at a locker (the Dead Drop perk):
    -- he is served, but not in person: half the points of a full order.
    function Customers.pickup(name, drug, grams, dollars)
        local c = Customers.is(name)
        if c == nil then
            return nil
        end
        c.points = math.clamp(c.points + PICKUP, 0, TOP)
        c.deals += 1
        c.grams += grams
        c.spent += dollars
        c.drugs[drug.id] = (c.drugs[drug.id] or 0) + grams
        c.lastDrug, c.lastGrams = drug.name, grams
        save()
        log(string.format("customer / %s / pickup / %d points / %d deals", name, c.points, c.deals))
        return c
    end

    -- The player removes a contact himself: he is gone, with no hard feelings.
    function Customers.remove(name)
        local c = Customers.is(name)
        if c == nil then
            return false
        end
        table.remove(list, table.find(list, c))
        save()
        log(string.format("customer / %s / removed by the player / %d points / %d deals", name, c.points, c.deals))
        return true
    end

    function Customers.reset()
        for i = #list, 1, -1 do
            table.remove(list, i)
        end
        save()
    end

    return Customers
end
