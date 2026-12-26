-- Leonida Connect: the drugs the player carries (`scripts/lib/lc_goods.luau`)
--
-- Reads the game's own inventory and moves drugs from it into the stash.
-- How the game holds drugs, and the item numbers, come from the Vice Hustling
-- mod by sylvester (CC BY-NC 4.0): a drug is an inventory item, one item of a
-- loose drug is one ounce, and loose drugs sit in the game's Stash Bag, which
-- the game removes by itself once it is empty.
--
-- Reading a count is a plain game call. Taking items out is not something a
-- script can do: that is asked of Vice Hustling's helper plugin, drug-inv.asi,
-- with one line in vise.log, exactly as that mod asks. Nothing is counted as
-- deposited until the carried count is seen to go down, so without the plugin
-- a deposit simply ends with nothing moved.
--
--   local Goods = require("lc_goods")(vise, log)
--   Goods.carried(drugs) -> { [drug id] = count } or nil
--   Goods.deposit(drug, room)      queue a deposit of what is carried of it, `room` at most
--   Goods.give(drug)               put one of it in the player's inventory (for testing)
--   Goods.cash() -> dollars in the pockets, or nil
--   Goods.pay(dollars)             cash into the pockets (a sale)
--   Goods.tick(dt, on_stored, on_end, on_given, on_paid)
--       on_stored gets a third value: the tag given to Goods.deposit (a sale has one)
--       on_paid(arrived, dollars) when a payment was seen to arrive, or was not
--       on_given(drug, count) when a give ended: 1 if it arrived, 0 if not
--       on_stored(drug, count) each time the count went down
--       on_end(moved, wanted) when the queue is empty again

return function(vise, log)
    local Goods = {}

    local QUANTITY = "INVENTORY::_INVENTORY_GET_ITEM_QUANTITY_WITH_ITEMID"
    local ASK = "drug_dealer: INV R " -- the helper plugin's own request line
    local ADD = "drug_dealer: INV A " -- and the one that adds an item
    local STASH_BAG = 0x8c703474 -- the game's bag that loose drugs are carried in
    local ADD_TRIES = 9 -- the plugin's ways to add an item, one per try
    local WAIT = 1.0 -- seconds given to the plugin for one try
    local TRIES = 3 -- the plugin has three ways to take an item, one per try
    local LIMIT = 45 -- seconds for one drug, whatever happens

    local function player()
        local ok, ped = pcall(vise.native.call, "PLAYER::PLAYER_PED_ID", "->h")
        if ok and type(ped) == "string" and #ped == 16 then
            return ped
        end
        return nil
    end

    -- The player's inventory number: a large negative one; only -1 and 0 mean none.
    local function inventory(ped)
        local ok, inv = pcall(vise.native.call, "INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_PED", "h->i32", ped)
        if ok and type(inv) == "number" and inv ~= -1 and inv ~= 0 then
            return inv
        end
        return nil
    end

    -- How many of an item the inventory holds. The game call has a switch whose
    -- meaning is not known; the larger of the two answers is used.
    local function quantity(inv, hash)
        local best = 0
        for _, flag in ipairs({ false, true }) do
            local ok, n = pcall(vise.native.call, QUANTITY, "i32,u32,b->i32", inv, hash, flag)
            if ok and type(n) == "number" and n > best and n < 1000000 then
                best = n
            end
        end
        return best
    end

    -- The Stash Bag is counted the way Vice Hustling counts it: the other
    -- answer of the game call can still say 1 after the game took the bag away.
    local function bags(inv)
        local ok, n = pcall(vise.native.call, QUANTITY, "i32,u32,b->i32", inv, STASH_BAG, false)
        return if ok and type(n) == "number" and n > 0 and n < 1000000 then n else 0
    end

    function Goods.carried(drugs)
        local ped = player()
        local inv = if ped then inventory(ped) else nil
        if inv == nil then
            return nil
        end
        local out = {}
        for _, d in ipairs(drugs) do
            out[d.id] = quantity(inv, d.hash)
        end
        return out
    end

    -- Deposits ---------------------------------------------------------------
    local queue = {}
    local op = nil
    local moved, wanted = 0, 0

    local function send(ped)
        local handle = string.format("%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x", string.byte(ped, 1, 16))
        -- item, how many, whose, which try, and the carried count (so the plugin
        -- takes from the stack carried and not one stored elsewhere)
        vise.log(string.format("%s%08x %d %s %d %d", ASK, op.drug.hash, op.qty, handle, op.try, op.before))
    end

    function Goods.deposit(drug, room, tag)
        if room == nil or room < 1 then
            return
        end
        for _, queued in ipairs(queue) do
            if queued.drug == drug then
                return
            end
        end
        if op == nil or op.drug ~= drug then
            table.insert(queue, { drug = drug, room = math.floor(room), tag = tag })
        end
    end

    function Goods.busy()
        return op ~= nil or #queue > 0
    end

    -- Giving: one item into the player's inventory. Loose drugs only fit in the
    -- Stash Bag, so the bag is given first when the player has none.
    local gift = nil
    local function ask_add(ped)
        local handle = string.format("%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x", string.byte(ped, 1, 16))
        vise.log(string.format("%s%08x 1 %s %d", ADD, if gift.bag then STASH_BAG else gift.drug.hash, handle, gift.try))
    end

    function Goods.give(drug)
        if gift ~= nil then
            return false -- one at a time
        end
        gift = { drug = drug, start = true }
        return true
    end

    function Goods.giving()
        return gift ~= nil
    end

    local function give_tick(dt, ped, inv, on_given)
        local g = gift
        if g.start then
            g.start = false
            g.bag = bags(inv) < 1
            g.forced = g.bag -- a bag asked for now is not asked for a second time
            g.before = quantity(inv, g.drug.hash)
            g.try, g.wait = 0, WAIT
            ask_add(ped)
            return
        end
        if g.bag then
            if bags(inv) > 0 or (g.blind and g.wait <= WAIT - 0.5) then
                g.bag, g.try, g.wait = false, 0, WAIT
                g.before = quantity(inv, g.drug.hash)
                ask_add(ped)
                return
            end
        elseif quantity(inv, g.drug.hash) > g.before then
            gift = nil
            on_given(g.drug, 1)
            return
        end
        g.wait -= dt
        if g.wait > 0 then
            return
        end
        g.try += 1
        g.wait = WAIT
        if not g.bag and not g.forced and g.try >= 1 then
            -- The game refused the drug though a bag was counted: a bag is asked
            -- for all the same, once, then the drug again.
            g.forced, g.blind, g.bag, g.try = true, true, true, 0
            log("give / " .. g.drug.name .. " was refused, a stash bag is asked for first")
            ask_add(ped)
            return
        end
        if g.try >= ADD_TRIES then
            log(string.format("give gave up / %s / %s", g.drug.name, if g.bag then "no stash bag" else "no item"))
            gift = nil
            on_given(g.drug, 0)
        else
            ask_add(ped)
        end
    end

    -- Cash: the dollars in the player's pockets (nil when the game does not
    -- say), and a payment. One request only, never asked twice: a second one
    -- could pay twice. on_paid tells whether the dollars were seen to arrive.
    local CASH = 0x7c407083
    local payment = nil
    local charge = nil
    local transfer = nil
    local bankpay = nil

    function Goods.cash()
        local ped = player()
        local inv = if ped then inventory(ped) else nil
        if inv == nil then
            return nil
        end
        local best = 0
        for _, flag in ipairs({ false, true }) do
            local ok, n = pcall(vise.native.call, QUANTITY, "i32,u32,b->i32", inv, CASH, flag)
            if ok and type(n) == "number" and n > best then
                best = n
            end
        end
        return best
    end

    -- The most cash the pockets hold, as the game itself has it (the limit sits
    -- on the cash item, for the slot of carried cash), or nil when the game
    -- gives no plausible answer. The order of the call's values is not known
    -- for sure: the ways are tried in turn and the one that answers is kept.
    local POCKET = 0xf8248dc6
    local LIMIT_CALL = "ITEMDATABASE::_ITEMDATABASE_GET_ITEM_MAX_COUNT_IN_SLOT"
    local WAYS = { { 0, CASH, POCKET }, { CASH, POCKET, 0 }, { 1, CASH, POCKET } }
    local way, told = nil, false

    function Goods.wallet()
        for i = way or 1, way or #WAYS do
            local w = WAYS[i]
            local ok, n = pcall(vise.native.call, LIMIT_CALL, if i == 2 then "u32,u32,i32->i32" else "i32,u32,u32->i32", w[1], w[2], w[3])
            if ok and type(n) == "number" and n >= 20000 and n <= 1000000000 then
                if way == nil then
                    way = i
                    log(string.format("pocket limit / the game says $%d (way %d)", n, i))
                end
                return n
            elseif not told then
                log(string.format("pocket limit / way %d gave %s", i, tostring(n)))
            end
        end
        told = true
        return nil
    end

    function Goods.pay(dollars)
        local ped = player()
        if ped == nil or dollars < 1 or payment ~= nil then
            return false
        end
        local handle = string.format("%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x", string.byte(ped, 1, 16))
        payment = { dollars = dollars, before = Goods.cash() or 0, wait = 4 }
        vise.log(string.format("%s%08x %d %s 0", ADD, CASH, dollars, handle))
        return true
    end

    function Goods.paying()
        return payment ~= nil or charge ~= nil or transfer ~= nil or bankpay ~= nil
    end

    -- A payment out of the BuckMe account, never out of the pockets (the
    -- plugin's own "Y" request). All or nothing. The plugin answers with two key
    -- codes: 0xE0 paid, 0xE5 not paid (too little on the account).
    function Goods.bank_pay(dollars, what)
        local ped = player()
        if ped == nil or dollars < 1 or bankpay ~= nil or transfer ~= nil or vise.input.is_key_down == nil then
            return false
        end
        local handle = string.format("%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x", string.byte(ped, 1, 16))
        bankpay = { dollars = dollars, age = 0, what = what }
        vise.log(string.format("drug_dealer: INV Y %08x %d %s 0", CASH, dollars, handle))
        return true
    end

    function Goods.banking()
        return transfer ~= nil
    end

    -- A transfer: dollars the mod holds go straight into the BuckMe account, in
    -- one deposit that does not pass through the pockets (the plugin's own "K"
    -- request with its "direct" mark, as Vice Hustling banks cash put aside).
    -- The plugin answers with two key codes: 0xE8 moved, 0x07 not moved.
    function Goods.bank(dollars)
        local ped = player()
        if ped == nil or dollars < 1 or transfer ~= nil or vise.input.is_key_down == nil then
            return false
        end
        local handle = string.format("%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x", string.byte(ped, 1, 16))
        transfer = { dollars = dollars, age = 0 }
        vise.log(string.format("drug_dealer: INV K %08x %d %s 0 1", CASH, dollars, handle))
        return true
    end

    -- A purchase: dollars out of the pockets, all or nothing (the plugin's own
    -- "P" request, as Vice Hustling pays its Plug). One request only. on_charged
    -- tells whether the cash was seen to go down, with what was given along.
    function Goods.charge(dollars, what)
        local ped = player()
        local cash = Goods.cash()
        if ped == nil or cash == nil or dollars < 1 or charge ~= nil or payment ~= nil then
            return false
        end
        local handle = string.format("%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x%02x", string.byte(ped, 1, 16))
        charge = { dollars = dollars, before = cash, wait = 4, what = what }
        vise.log(string.format("drug_dealer: INV P %08x %d %s 0 %d", CASH, dollars, handle, cash))
        return true
    end

    function Goods.tick(dt, on_stored, on_end, on_given, on_paid, on_charged, on_banked)
        if bankpay ~= nil then
            bankpay.age += dt
            if bankpay.age > 0.6 then
                local okY, yes = pcall(vise.input.is_key_down, 0xE0)
                local okN, no = pcall(vise.input.is_key_down, 0xE5)
                if okY and yes == true then
                    local b = bankpay
                    bankpay = nil
                    on_charged(true, b.dollars, b.what)
                elseif (okN and no == true) or bankpay.age > 8 then
                    local b = bankpay
                    bankpay = nil
                    b.what.refused = okN and no == true
                    on_charged(false, b.dollars, b.what)
                end
            end
        end
        if transfer ~= nil then
            transfer.age += dt
            -- the first moments are skipped: the answer of an earlier transfer may still be up
            if transfer.age > 0.6 then
                local okY, yes = pcall(vise.input.is_key_down, 0xE8)
                local okN, no = pcall(vise.input.is_key_down, 0x07)
                if okY and yes == true then
                    local t = transfer
                    transfer = nil
                    on_banked(true, t.dollars)
                elseif (okN and no == true) or transfer.age > 8 then
                    local t = transfer
                    transfer = nil
                    on_banked(false, t.dollars)
                end
            end
        end
        if charge ~= nil then
            local now = Goods.cash()
            charge.wait -= dt
            if now ~= nil and now < charge.before then
                local c = charge
                charge = nil
                on_charged(true, c.dollars, c.what)
            elseif charge.wait <= 0 then
                local c = charge
                charge = nil
                on_charged(false, c.dollars, c.what)
            end
        end
        if payment ~= nil then
            local now = Goods.cash()
            payment.wait -= dt
            if now ~= nil and now > payment.before then
                local p = payment
                payment = nil
                on_paid(true, p.dollars, now - p.before)
            elseif payment.wait <= 0 then
                local p = payment
                payment = nil
                on_paid(false, p.dollars, 0)
            end
        end
        if op == nil and #queue == 0 and gift == nil then
            return
        end
        local ped = player()
        local inv = if ped then inventory(ped) else nil
        if inv == nil then
            return -- the game is not ready: try again next tick
        end
        if gift ~= nil then
            give_tick(dt, ped, inv, on_given)
        end
        if op == nil and #queue == 0 then
            return
        end
        if op == nil then
            local asked = table.remove(queue, 1)
            local drug = asked.drug
            local n = quantity(inv, drug.hash)
            if n > 0 then
                local take = math.min(n, asked.room)
                op = { drug = drug, before = n, room = take, qty = take, try = 0, wait = WAIT, left = LIMIT, single = false, tag = asked.tag }
                wanted += take
                send(ped)
            end
        else
            local now = quantity(inv, op.drug.hash)
            op.left -= dt
            if now < op.before then
                local took = op.before - now
                moved += took
                op.before = now
                op.room -= took
                on_stored(op.drug, took, op.tag)
                if now <= 0 or op.room <= 0 then
                    op = nil
                else
                    op.qty, op.try, op.wait = if op.single then 1 else math.min(now, op.room), 0, WAIT
                    send(ped)
                end
            elseif op.left <= 0 then
                op = nil
            else
                op.wait -= dt
                if op.wait <= 0 then
                    op.try += 1
                    op.wait = WAIT
                    if op.try >= TRIES and not op.single and op.qty > 1 then
                        -- the whole stack at once did not work: one at a time from here on
                        op.single, op.qty, op.try = true, 1, 0
                        send(ped)
                    elseif op.try >= TRIES then
                        log(string.format("deposit gave up / %s / %d left", op.drug.name, op.before))
                        op = nil
                    else
                        send(ped)
                    end
                end
            end
        end
        if op == nil and #queue == 0 then
            local m, w = moved, wanted
            moved, wanted = 0, 0
            on_end(m, w)
        end
    end

    return Goods
end
