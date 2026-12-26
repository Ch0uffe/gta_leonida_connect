-- Leonida Connect: the screen (`scripts/lib/lc_ui.luau`)
--
-- Draws the menu with vise.ui and keeps its state. The widgets follow the
-- React Aria patterns of the same names (Tabs, ListBox): one focused item per
-- list, a visible focus ring, selection that follows focus, Home / End, and an
-- action on Enter. Nothing here calls the game: the script that owns this
-- module reads the keys, passes them to `tick`, and acts on what it returns.
--
--   local Screen = require("lc_ui")(Data)
--   Screen.tick(dt, pressed)   -- pressed: { up, down, left, right, accept, back, alt, home, last, tab_left, tab_right }
--   Screen.draw(vise.ui)
--   Screen.inspect = function(place) -> { kind = "capture" | "abandon", enabled, note? }?
--   Screen.set_base(place name or nil, status)   -- status: "secure", "occupied", "unlinked", "unknown"
--   Screen.set_stash({ [drug id] = quantity })   -- what the Drugs tab lists
--   Screen.set_carried({ [drug id] = quantity } or nil)   -- what the player has on them
--   Screen.set_keeper(boolean)   -- true while the player is with the keeper: deposits allowed
--
-- Tabs: Gangs, and Drugs, which is disabled until there is a base. Q / E (or
-- LB / RB) move between tabs; a disabled tab is skipped, as in React Aria.
--
-- `tick` returns nil or one request for the owner: { waypoint = place },
-- { capture = place }, { abandon = true }, { deposit = drug or "all" }, { find_buyer = drug }, { cancel_buyer = true }
-- or { closed = true }.

return function(Data)
    local Screen = {}

    -- Look ----------------------------------------------------------------
    local C = {
        scrim = { 0, 0, 0 },
        edge = { 0.21, 0.23, 0.27 },
        panel = { 0.133, 0.145, 0.169 },
        well = { 0.067, 0.078, 0.102 },
        row = { 0.133, 0.145, 0.169 },
        rowOn = { 0.180, 0.195, 0.225 },
        line = { 0.20, 0.215, 0.24 },
        text = { 1, 1, 1 },
        muted = { 0.64, 0.65, 0.67 },
        faint = { 0.42, 0.44, 0.47 },
        focus = { 0.239, 0.788, 0.992 },
        track = { 0.275, 0.275, 0.275 },
        card = { 0.067, 0.078, 0.102 },
        icon = { 0.49, 0.55, 0.69 },
        land = { 0.135, 0.150, 0.175 },
        coast = { 0.30, 0.33, 0.38 },
        you = { 1, 1, 1 },
        crew = { 0.37, 0.96, 0.77 },
        dark = { 0.067, 0.078, 0.102 },
    }
    local W, H = 1440, 900

    local function rgb(hex: number)
        return {
            bit32.band(bit32.rshift(hex, 16), 255) / 255,
            bit32.band(bit32.rshift(hex, 8), 255) / 255,
            bit32.band(hex, 255) / 255,
        }
    end

    -- Data ----------------------------------------------------------------
    -- (1.2.2) the shops, bars and homes of the land (x, y pairs): the towns of the Orders map
    local okSpots, Spots = pcall(require, "lc_spots")
    if not okSpots or type(Spots) ~= "table" then
        Spots = nil
    end
    -- (1.2.3) The roads of the land (lc_roads_1, _2...: lines of x, y pairs with
    -- their class), as segments in a grid of cells, so that the map only looks
    -- at those near what it shows. Built the first time the map is drawn.
    local ROAD_CELL = 600 -- metres
    local roads = nil
    local function load_roads()
        local r = { x1 = {}, y1 = {}, x2 = {}, y2 = {}, cls = {}, cells = {}, seen = {}, stamp = 0, n = 0 }
        local part = 1
        while part <= 9 do
            local ok, lines = pcall(require, "lc_roads_" .. part)
            if not ok or type(lines) ~= "table" then
                break
            end
            for _, l in ipairs(lines) do
                local cls = l[1]
                for i = 2, #l - 3, 2 do
                    local n = r.n + 1
                    r.n = n
                    r.x1[n], r.y1[n], r.x2[n], r.y2[n], r.cls[n], r.seen[n] = l[i], l[i + 1], l[i + 2], l[i + 3], cls, 0
                    local ca, cb = math.floor(math.min(l[i], l[i + 2]) / ROAD_CELL), math.floor(math.max(l[i], l[i + 2]) / ROAD_CELL)
                    local ra, rb = math.floor(math.min(l[i + 1], l[i + 3]) / ROAD_CELL), math.floor(math.max(l[i + 1], l[i + 3]) / ROAD_CELL)
                    for cx = ca, cb do
                        for cy = ra, rb do
                            local key = cx * 4096 + cy
                            local cell = r.cells[key]
                            if cell == nil then
                                cell = {}
                                r.cells[key] = cell
                            end
                            table.insert(cell, n)
                        end
                    end
                end
            end
            part += 1
        end
        return r
    end
    Screen.roadsMost = 3000 -- lines of road drawn in one frame at most (the widest roads first)
    -- The player's crew comes first; it holds the base, when there is one.
    local PLAYER = "Player"
    local gangs = { { id = PLAYER, name = "Your crew", kind = "Your base", home = "No base yet", color = C.crew, places = {} } }
    for _, g in ipairs(Data.gangs) do
        table.insert(gangs, { id = g.id, name = g.name, kind = g.kind, home = g.home, color = rgb(g.color), places = {} })
    end
    local baseName = nil :: string?
    local baseStatus = "unknown"
    local function by_name(a, b)
        return a.name < b.name
    end
    -- Sorts every place under the gang that holds it now.
    local function regroup()
        for _, g in ipairs(gangs) do
            table.clear(g.places)
        end
        for _, p in ipairs(Data.places) do
            local owner = if p.name == baseName then PLAYER else p.gang
            for _, g in ipairs(gangs) do
                if g.id == owner then
                    table.insert(g.places, p)
                    break
                end
            end
        end
        for _, g in ipairs(gangs) do
            table.sort(g.places, by_name)
        end
        gangs[1].home = baseName or "No base yet"
    end
    regroup()
    Screen.gangs = gangs

    -- The map: bounds of the outline, and the land as horizontal strips.
    local minX, maxX, minY, maxY = math.huge, -math.huge, math.huge, -math.huge
    for _, loop in ipairs(Data.coast) do
        for i = 1, #loop, 2 do
            minX, maxX = math.min(minX, loop[i]), math.max(maxX, loop[i])
            minY, maxY = math.min(minY, loop[i + 1]), math.max(maxY, loop[i + 1])
        end
    end
    local STRIP = 80 -- metres
    local strips = {}
    do
        local y = maxY - STRIP / 2
        while y > minY do
            local cuts = {}
            for _, loop in ipairs(Data.coast) do
                local n = #loop
                for i = 1, n - 3, 2 do
                    local x1, y1, x2, y2 = loop[i], loop[i + 1], loop[i + 2], loop[i + 3]
                    if (y1 > y) ~= (y2 > y) then
                        table.insert(cuts, x1 + (y - y1) * (x2 - x1) / (y2 - y1))
                    end
                end
            end
            table.sort(cuts)
            for i = 2, #cuts, 2 do
                table.insert(strips, { cuts[i - 1], y + STRIP / 2, cuts[i] - cuts[i - 1] })
            end
            y -= STRIP
        end
    end
    Screen.bounds = { minX, maxX, minY, maxY }
    Screen.strips = strips

    -- State ---------------------------------------------------------------
    local state = {
        open = false,
        tab = 1, -- 1 Gangs, 2 Drugs
        drug = 1, -- focused card of the Stash tab
        profileAction = 1, -- in the Profile tab: 1 buy the next level, 2 send the wallet to BuckMe, 3 and up: a line of the unlocks
        order = 1, -- the line of the Orders tab that has the keys
        house = 1, -- the line of the Stash houses tab that has the keys
        customer = 1, -- the line of the Customers tab that has the keys
        houseBtn = 1, -- which of its buttons: 1 buy or GPS, 2 (Debug) move here
        orderBtn = 1, -- which of its two buttons: 1 the marker, 2 cancel the order
        shop = nil, -- the shop of a seller, while it is open: { seller, items, index, size }
        stashZone = "cards", -- "cards", "actions" (the quick actions of the selected card) or "view" (the switch of the chart)
        stashView = "you", -- (1.2.1) what the chart at the top of Stash counts: "you" (the pockets) or "stash"
        action = 1, -- focused quick action, for the selected drug: 1 Deposit in stash, 2 Withdraw (with the keeper only)
        take = 3, -- which of TAKES the Withdraw action takes
        gang = 1, -- selected (and focused) gang
        zone = "gangs", -- what has the focus: "gangs", "places", "menu", "dialog" or "drugs"
        place = 1, -- focused place of the selected gang
        menu = nil :: any, -- { place, items = { { id, label, enabled, note? } }, index }
        dialog = nil :: any, -- { title, body, confirm, request, index } (index 1 Cancel, 2 confirm)
        toasts = {}, -- the messages on screen, oldest first: { text, kind, left }
        player = nil :: { number }?,
    }
    Screen.state = state
    -- Tabs keep their numbers (1 Gang, 2 Stash, 3 Profile, 4 Orders) and are shown in ORDER.
    local TAB = { "Gang", "Stash", "Profile", "Orders", "Debug", "Lockers", "Customers", "Perks" }
    local ORDER = { 3, 1, 2, 6, 4, 7, 8 }
    -- The Debug tab (5), for trying the mod out: shown last, when the owner asks for it.
    -- Its lines: an id the owner knows, a label, and `step` for those that left and right change.
    local DEBUG = {
        { id = "level", label = "Level", step = true },
        { id = "slots", label = "Order slots", step = true },
        { id = "add1k", label = "Add $1,000 to the LC wallet" },
        { id = "add10k", label = "Add $10,000 to the LC wallet" },
        { id = "add100k", label = "Add $100,000 to the LC wallet" },
        { id = "empty", label = "Empty the LC wallet" },
        { id = "sellers", label = "Unlock every seller" },
        { id = "lockers", label = "Unlock every locker" },
        { id = "customer", label = "Add a customer (50 points)" },
        { id = "cops", label = "The police see a deal (as at my level)" },
        { id = "copsnext", label = "The police see my next deal" },
        { id = "trapnext", label = "My next deal is a trap" },
        { id = "revenge", label = "A lost customer comes back now" },
        { id = "give", label = "Give 50g of every drug you can get" },
        { id = "drop", label = "Empty what you carry" },
        { id = "orders", label = "New orders now" },
        { id = "wait", label = "End the wait between orders" },
        { id = "coords", label = "Save my coordinates (to vise.log)" },
        { id = "reset", label = "Reset the profile" },
        { id = "perks", label = "Perks: all at rank III, or none" },
    }
    -- The Gang tab (1): capturing a gang's place as a base. Taken out of the menu
    -- in 0.33 (it played little part in the mod); the code stays, for later.
    -- Without it the Stash tab is always open.
    local gangsOn = true
    function Screen.set_gangs(on)
        gangsOn = on == true
        local at = table.find(ORDER, 1)
        if gangsOn and at == nil then
            table.insert(ORDER, 2, 1)
        elseif not gangsOn and at ~= nil then
            table.remove(ORDER, at)
            if state.tab == 1 then
                state.tab, state.zone = 3, "profile"
            end
        end
    end
    local debugView = {} -- what the lines show, given by the owner
    function Screen.set_debug(on, view)
        local at = table.find(ORDER, 5)
        if on and at == nil then
            table.insert(ORDER, 5)
        elseif not on and at ~= nil then
            table.remove(ORDER, at)
            if state.tab == 5 then
                state.tab, state.zone = 3, "profile"
            end
        end
        if type(view) == "table" then
            debugView = view
        end
    end
    Screen.tabs = { "Profile", "Gang", "Stash", "Orders" }
    -- The board of the Orders tab, given by the owner: { id, who, drug, grams,
    -- rate, market, cost, far, active }, and which line has the keys.
    local orders = {}
    local orderWaits = {} -- seconds before each empty slot gets its order, the shortest first
    -- The slots: { open, max, cost }: how many orders the board holds, the most
    -- it can, and what the next slot costs (nil: there is none left to unlock).
    local orderSlots = { open = 5, max = 5, cost = nil }
    function Screen.set_orders(list, wait, slots)
        orderWaits = {}
        if type(wait) == "table" then
            for _, t in ipairs(wait) do
                table.insert(orderWaits, t)
            end
            table.sort(orderWaits)
        elseif type(wait) == "number" and wait > 0 then
            orderWaits = { wait }
        end
        if type(slots) == "table" then
            orderSlots = slots
        end
        -- the list is sorted again as the player moves: the keys stay on the same order
        local held = orders[state.order]
        local onSlot = held == nil and state.order > #orders and #orders > 0
        orders = if type(list) == "table" then list else {}
        if onSlot then
            state.order = #orders + 1 -- the keys were on "Unlock new slot": they stay there
        end
        if held ~= nil then
            for i, o in ipairs(orders) do
                if o.id == held.id then
                    state.order = i
                    break
                end
            end
        end
    end
    local walletNow, walletBusy = 0, false -- the mod's wallet, and whether a transfer is under way
    function Screen.set_wallet(dollars, busy)
        walletNow = if type(dollars) == "number" then dollars else 0
        walletBusy = busy == true
    end
    -- What can be unlocked, for the Profile tab: the sellers, given by the owner
    -- as { id, name, cost, open, sells }.
    local unlocks = {}
    function Screen.set_unlocks(sellers)
        unlocks = if type(sellers) == "table" then sellers else {}
    end
    local profile = nil -- what the Profile tab shows, given by the owner
    function Screen.set_profile(view)
        profile = view
    end
    -- A drug is locked until the player's level opens it (1.0.3) and a seller
    -- who sells it is open (what the player already holds, on him or in the
    -- stash, is never locked).
    local function level_short(d)
        return profile ~= nil and (profile.level or 1) < (d.unlock or 1)
    end
    local function is_locked(d)
        if Screen.unlockAll or (d.amount or 0) > 0 or (d.carried or 0) > 0 then
            return false
        end
        if level_short(d) then
            return true
        end
        for _, u in ipairs(unlocks) do
            if u.open and u.stock ~= nil and u.stock[d.id] then
                return false
            end
        end
        return true
    end
    Screen.is_locked = is_locked
    Screen.unlockAll = false -- true: every drug is open whatever the level (for trying things out)
    -- Why a drug is locked, in a sentence: its level, or the seller who has it
    local function locked_why(d)
        if level_short(d) then
            return string.format("%s opens at level %d.", d.name, d.unlock or 1)
        end
        for _, u in ipairs(unlocks) do
            if u.stock ~= nil and u.stock[d.id] then
                return if u.cost then string.format("%s is sold by %s. Unlock him first.", d.name, u.name)
                    else string.format("%s is sold by %s, who sells from level %d.", d.name, u.name, u.level or 1)
            end
        end
        return string.format("%s has no seller yet.", d.name)
    end
    -- Who sells a locked drug: the first seller that has it.
    local function unlock_name(d)
        for _, u in ipairs(unlocks) do
            if u.stock ~= nil and u.stock[d.id] then
                return u.name
            end
        end
        return "no seller yet"
    end

    -- The shop of a seller: a list over the game, opened by his prompt.
    local SIZES = { 1, 5, 10, 25, 50, 100, 250, 500 } -- grams bought at once
    local TAKES = { 1, 5, 10, 25, 50, 100, 0 } -- grams taken out of the stash at once; 0: all of it
    local cashNow = nil :: number?
    function Screen.set_cash(dollars)
        cashNow = dollars
    end
    function Screen.open_shop(seller, items)
        state.open = true
        state.menu, state.dialog = nil, nil
        state.zone = "shop"
        state.shop = { seller = seller, items = items, index = 1, size = 1 }
    end
    function Screen.shop_price(item, grams)
        return math.floor(item.price * grams + 0.5)
    end
    local CAPACITY = 1000 -- grams of one drug the stash holds: what the stash houses owned add up to
    Screen.capacity = CAPACITY
    function Screen.set_capacity(grams)
        if type(grams) == "number" and grams >= 0 then
            CAPACITY = math.floor(grams)
            Screen.capacity = CAPACITY
        end
    end
    -- The Stash houses tab (6): the places that can be bought, given by the owner
    -- as { id, name, area, cost, grams, open, x, y, z, far }; `houseMove`: the
    -- Debug button that puts a house where the player stands.
    -- The Customers tab (7): the buyers who come back, given by the owner as
    -- { name, points, top, level, nextAt, nextName, deals, grams, spent, short, favourite, lastDrug, lastGrams }.
    local customers = {}
    -- The perks (1.0.3): { id, name, kind, text, rank, top, ranks = { { text, cost, level, owned } }, cost, needs, locked }
    local perks = {}
    function Screen.set_perks(list)
        perks = if type(list) == "table" then list else {}
    end
    -- (1.1.1) What the hints name: the keys of the keyboard, or the buttons of the
    -- controller when it was used last. Set by the owner.
    local pad = false
    function Screen.set_device(device)
        pad = device == "pad"
    end
    local function accept_name()
        return if pad then "A" else "Enter"
    end
    function Screen.set_customers(list)
        customers = if type(list) == "table" then list else {}
    end
    -- Since 0.43 the lockers are lines of the Profile tab, under the sellers;
    -- the tab is only shown when the owner asks for it (`tab`), to place them.
    local houses, houseMove = {}, false
    function Screen.set_houses(list, room, debug, tab)
        houses = if type(list) == "table" then list else {}
        houseMove = debug == true
        local at = table.find(ORDER, 6)
        if (#houses == 0 or tab ~= true) and at ~= nil then
            table.remove(ORDER, at)
            if state.tab == 6 then
                state.tab, state.zone = 3, "profile"
            end
        elseif #houses > 0 and tab == true and at == nil then
            table.insert(ORDER, (table.find(ORDER, 2) or 1) + 1, 6)
        end
    end

    local drugs = {}
    for _, d in ipairs(Data.drugs) do
        table.insert(drugs, { id = d.id, name = d.name, unit = d.unit, hash = d.hash, price = d.price, short = d.short, unlock = d.unlock or 1, kind = d.kind, color = rgb(d.color), amount = 0, carried = 0 })
    end
    -- A price level from 1 to 5 for the card's
    -- pictogram ($$$$$, as many lit as the level).
    local LEVELS = { 20, 60, 150, 300 } -- dollars a gram: up to each, one more level
    for _, d in ipairs(drugs) do
        d.price = if type(d.price) == "number" then d.price else 0
        d.tier = 1
        for _, top in ipairs(LEVELS) do
            if d.price > top then
                d.tier += 1
            end
        end
    end
    -- The cheapest first.
    table.sort(drugs, function(a, b)
        if a.price ~= b.price then
            return a.price < b.price
        end
        return a.name < b.name
    end)
    Screen.drugs = drugs

    -- Which drugs the player wants orders for: { [drug id] = false } for those he
    -- does not sell (every other one is for sale).
    function Screen.set_selling(off)
        for _, d in ipairs(drugs) do
            d.selling = not (type(off) == "table" and off[d.id] == false)
        end
    end
    Screen.set_selling(nil)

    -- The owner gives the content of the stash.
    function Screen.set_stash(stash)
        for _, d in ipairs(drugs) do
            local n = if type(stash) == "table" then stash[d.id] else nil
            d.amount = if type(n) == "number" and n > 0 then math.floor(n) else 0
        end
    end

    -- What the player carries (nil: the game does not say), and whether the
    -- keeper is here to take it.
    local carriedKnown, atKeeper, working = false, false, false
    function Screen.set_carried(carried)
        carriedKnown = type(carried) == "table"
        for _, d in ipairs(drugs) do
            local n = if carriedKnown then carried[d.id] else nil
            d.carried = if type(n) == "number" and n > 0 then math.floor(n) else 0
        end
    end

    function Screen.set_keeper(here: boolean, busy: boolean?)
        atKeeper = here == true
        working = busy == true
    end

    local scrollTop = 0 -- the first row of cards in view

    local function money(n)
        local s = tostring(math.floor(n))
        local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
        return "$" .. (out:gsub("^,", ""))
    end
    Screen.money = money

    local function show_tab(index: number)
        state.tab = index
        state.menu, state.dialog = nil, nil
        state.zone = if index == 2 then "drugs" elseif index == 3 then "profile" elseif index == 4 then "orders" elseif index == 5 then "debug" elseif index == 6 then "houses" elseif index == 7 then "customers" elseif index == 8 then "perks" else "gangs"
        state.stashZone = "cards"
    end

    -- Opens the menu on the Drugs tab (the keeper of the base does this).
    function Screen.open_stash()
        state.stashView = "stash" -- at the locker, the stash is what matters
        state.open = true
        if baseName ~= nil or not gangsOn then
            show_tab(2)
        else
            show_tab(1)
        end
    end

    function Screen.open()
        state.open = true
        state.tab = 3 -- the first tab: Profile
        state.zone = "profile"
        state.menu, state.dialog = nil, nil
        state.gang = math.clamp(state.gang, 1, #gangs)
    end

    -- The owner tells which place is the base (nil: none) and how it stands.
    function Screen.set_base(name: string?, status: string?)
        local changed = name ~= baseName
        baseName = name
        baseStatus = status or "unknown"
        if changed then
            regroup()
            state.menu, state.dialog = nil, nil
            state.gang = 1
            state.place = 1
            if gangsOn then
                state.tab = 1
                state.zone = if name then "places" else "gangs"
            end
        end
    end

    function Screen.base()
        return baseName, baseStatus
    end

    -- Set by the owner: what can be done with a place, apart from the GPS.
    Screen.inspect = nil :: ((any) -> any)?

    function Screen.close()
        state.open = false
        if state.shop ~= nil then
            state.shop = nil
            state.tab, state.zone = 3, "profile"
        end
    end

    function Screen.toggle()
        if state.open then
            Screen.close()
        else
            Screen.open()
        end
        return state.open
    end

    -- A message at the bottom right of the screen, menu open or not, in the
    -- manner of the game's own notices: a ring with a sign in it, a title, the
    -- text. Several stack, the newest lowest. kind: "good" (done), "cash" (money
    -- came or went as wanted), "bad" (something lost), "warn" (it could not be
    -- done), or nothing for plain news. `title` is optional.
    local TOAST_SECONDS = { good = 5, cash = 5, bad = 8, warn = 6, skull = 9 }
    local TOAST_TITLE = { good = "Done", cash = "Deal", bad = "Lost", warn = "Not possible", skull = "Revenge" }
    function Screen.toast(text: string, kind: string?, title: string?)
        for i, t in ipairs(state.toasts) do
            if t.text == text then
                table.remove(state.toasts, i) -- said again: it moves to the bottom, timer new
                break
            end
        end
        table.insert(state.toasts, { text = text, kind = kind, title = title or TOAST_TITLE[kind or ""] or "Leonida Connect", left = TOAST_SECONDS[kind or ""] or 4.5 })
        while #state.toasts > 4 do
            table.remove(state.toasts, 1)
        end
    end

    function Screen.set_player(x: number?, y: number?)
        state.player = if x and y then { x, y } else nil
    end

    -- ListBox keys: moves `index` within 1..count; no wrap, as in React Aria.
    local function list_keys(index: number, count: number, pressed): number
        if count == 0 then
            return 1
        end
        if pressed.up then
            index -= 1
        elseif pressed.down then
            index += 1
        elseif pressed.home then
            index = 1
        elseif pressed.last then
            index = count
        end
        return math.clamp(index, 1, count)
    end

    -- Returns nil, or a request for the owner: { waypoint = place } or { closed = true }.
    Screen.holdSeconds = 1.2 -- how long Enter is held to remove a contact
    function Screen.tick(dt: number, pressed)
        for i = #state.toasts, 1, -1 do
            local t = state.toasts[i]
            t.left -= dt
            if t.left <= 0 then
                table.remove(state.toasts, i)
            end
        end
        if not state.open then
            return nil
        end
        -- Tabs: Q / E, from a list only (not from a menu or a dialog)
        if (pressed.tab_left or pressed.tab_right) and state.zone ~= "menu" and state.zone ~= "dialog" and state.zone ~= "shop" then
            local step = if pressed.tab_right then 1 else -1
            local to = (table.find(ORDER, state.tab) or 1) + step
            if ORDER[to] == 2 and baseName == nil and gangsOn then
                to += step -- Stash is locked without a base: it is skipped
            end
            if ORDER[to] ~= nil then
                show_tab(ORDER[to])
            end
            return nil
        end
        if state.zone == "houses" then
            state.house = math.clamp(state.house, 1, math.max(1, #houses))
            local h = houses[state.house]
            if pressed.back then
                Screen.close()
                return { closed = true }
            elseif pressed.up then
                state.house = math.max(1, state.house - 1)
                state.houseBtn = 1
            elseif pressed.down then
                state.house = math.min(math.max(1, #houses), state.house + 1)
                state.houseBtn = 1
            elseif pressed.left then
                state.houseBtn = 1
            elseif pressed.right and houseMove then
                state.houseBtn = 2
            elseif pressed.accept and h ~= nil then
                if state.houseBtn == 2 and houseMove then
                    return { house_move = h.id }
                elseif h.open then
                    return { waypoint = { name = h.name, x = h.x, y = h.y, z = h.z or 0 } }
                end
                return { buy_house = h.id }
            end
            return nil
        end
        if state.zone == "perks" then
            state.perk = math.clamp(state.perk or 1, 1, math.max(1, #perks))
            local p = perks[state.perk]
            if pressed.back then
                Screen.close()
                return { closed = true }
            elseif pressed.up then
                state.perk = math.max(1, state.perk - 1)
            elseif pressed.down then
                state.perk = math.min(math.max(1, #perks), state.perk + 1)
            elseif pressed.accept and p ~= nil then
                return { buy_perk = p.id }
            end
            return nil
        end
        if state.zone == "customers" then
            state.customer = math.clamp(state.customer or 1, 1, math.max(1, #customers))
            -- Removing a contact asks for Enter held down (1.0.2): the hold starts
            -- on a press made here, fills the button, and is lost as soon as the
            -- key is let go or the keys move to another contact.
            local c = customers[state.customer]
            if c == nil or state.customerHold == nil or state.customerHold.name ~= c.name or not pressed.accept_held then
                state.customerHold = nil
            end
            -- one contact a hold: the key is let go before another hold starts
            if not pressed.accept_held then
                state.customerHeld = nil
            end
            if pressed.back then
                state.customerHold = nil
                Screen.close()
                return { closed = true }
            elseif pressed.up then
                state.customerHold = nil
                state.customer = math.max(1, state.customer - 1)
            elseif pressed.down then
                state.customerHold = nil
                state.customer = math.min(math.max(1, #customers), state.customer + 1)
            elseif c ~= nil and state.customerHold ~= nil then
                state.customerHold.t += dt
                if state.customerHold.t >= Screen.holdSeconds then
                    state.customerHold = nil
                    state.customerHeld = true
                    return { remove_customer = c.name }
                end
            elseif c ~= nil and pressed.accept and not state.customerHeld then
                state.customerHold = { name = c.name, t = 0 }
            end
            return nil
        end
        if state.zone == "debug" then
            state.debug = math.clamp(state.debug or 1, 1, #DEBUG)
            local row = DEBUG[state.debug]
            if pressed.back then
                Screen.close()
                return { closed = true }
            elseif pressed.up then
                state.debug = math.max(1, state.debug - 1)
            elseif pressed.down then
                state.debug = math.min(#DEBUG, state.debug + 1)
            elseif row.step and pressed.left then
                return { debug = row.id, step = -1 }
            elseif row.step and (pressed.right or pressed.accept) then
                return { debug = row.id, step = 1 }
            elseif pressed.accept then
                return { debug = row.id }
            end
            return nil
        end
        if state.zone == "orders" then
            -- the orders, then the line that unlocks one more slot, while there is one
            local lines = math.max(1, #orders + (if orderSlots.cost ~= nil then 1 else 0))
            state.order = math.clamp(state.order, 1, lines)
            if pressed.back then
                Screen.close()
                return { closed = true }
            elseif pressed.up then
                state.order = math.max(1, state.order - 1)
                state.orderBtn = 1
            elseif pressed.down then
                state.order = math.min(lines, state.order + 1)
                state.orderBtn = 1
            elseif (pressed.left or pressed.right) and orders[state.order] ~= nil then
                -- the buttons as they stand on the screen: the marker, the dead drop
                -- when the order can go to a locker (3), cancelling the order (2)
                local row = if orders[state.order].dropShow then { 1, 3, 2 } else { 1, 2 }
                local at = table.find(row, state.orderBtn) or 1
                state.orderBtn = row[math.clamp(at + (if pressed.right then 1 else -1), 1, #row)]
            elseif pressed.accept and orders[state.order] == nil and orderSlots.cost ~= nil then
                return { unlock_slot = true }
            elseif pressed.accept and orders[state.order] ~= nil then
                local o = orders[state.order]
                -- two buttons side by side: the marker (put or removed), and cancelling the order
                if state.orderBtn == 2 then
                    state.orderBtn = 1
                    return { cancel_order = o.id }
                elseif state.orderBtn == 3 and o.dropShow then
                    state.orderBtn = 1
                    return { drop_order = o.id }
                end
                return { accept_order = o.id }
            end
            return nil
        end
        if state.zone == "shop" then
            local shop = state.shop
            if pressed.back then
                Screen.close()
                return { closed = true }
            elseif pressed.up then
                shop.index = math.max(1, shop.index - 1)
            elseif pressed.down then
                shop.index = math.min(#shop.items, shop.index + 1)
            elseif pressed.left then
                shop.size = math.max(1, shop.size - 1)
            elseif pressed.right then
                shop.size = math.min(#SIZES, shop.size + 1)
            elseif pressed.accept then
                local item = shop.items[shop.index]
                if item ~= nil and not is_locked(item.drug) then
                    return { buy = item, grams = SIZES[shop.size] }
                end
            end
            return nil
        end
        if state.zone == "profile" then
            if pressed.back then
                Screen.close()
                return { closed = true }
            end
            -- the button of the wallet on the left (2; levels are earned, there is
            -- no button 1 any more), the list of unlocks on the right (3 and up)
            if state.profileAction < 2 then
                state.profileAction = 2
            end
            -- the lines on the right: the sellers, then the lockers
            local lines = #unlocks + #houses
            if state.profileAction <= 2 then
                if pressed.right and lines > 0 then
                    state.profileAction = 3
                elseif pressed.accept and not walletBusy then
                    return { transfer = true } -- the wallet, to BuckMe
                end
            else
                local i = math.clamp(state.profileAction - 2, 1, math.max(1, lines))
                local u, h = unlocks[i], houses[i - #unlocks]
                if pressed.left then
                    state.profileAction = 2
                elseif pressed.up then
                    state.profileAction = 2 + math.max(1, i - 1)
                elseif pressed.down then
                    state.profileAction = 2 + math.min(lines, i + 1)
                elseif pressed.accept and u ~= nil and u.open and u.x ~= nil then
                    -- a seller who is unlocked: the GPS to where he stands
                    return { waypoint = { name = u.name, x = u.x, y = u.y, z = u.z or 0 } }
                elseif pressed.accept and u ~= nil and not u.open then
                    return if u.cost then { unlock_seller = u.id } else { seller_locked = u }
                elseif pressed.accept and h ~= nil and h.open then
                    -- a locker the player owns: the GPS to it
                    return { waypoint = { name = h.name, x = h.x, y = h.y, z = h.z or 0 } }
                elseif pressed.accept and h ~= nil then
                    return { buy_house = h.id }
                end
            end
            return nil
        end
        if state.zone == "drugs" then
            local COLS = 3
            local can = atKeeper and not working
            local function any_carried()
                for _, d in ipairs(drugs) do
                    if d.carried > 0 and d.amount < CAPACITY then
                        return true
                    end
                end
                return false
            end
            if pressed.back and state.stashZone ~= "cards" then
                state.stashZone = "cards" -- back from the quick actions to the card
                return nil
            elseif pressed.back then
                Screen.close()
                return { closed = true }
            elseif can and pressed.alt and any_carried() then
                return { deposit = "all" }
            end
            if state.stashZone == "view" then
                -- (1.2.1) the switch of the chart: pockets or stash
                if pressed.left then
                    state.stashView = "you"
                elseif pressed.right then
                    state.stashView = "stash"
                elseif pressed.accept then
                    state.stashView = if state.stashView == "you" then "stash" else "you"
                elseif pressed.down then
                    state.stashZone = "cards"
                end
            elseif state.stashZone == "actions" then
                local d = drugs[state.drug]
                -- Withdraw is only there with the keeper; on it, left and right set the quantity
                -- the last action says whether buyers may ask for this drug
                local last = if atKeeper then 3 else 2
                state.action = math.clamp(state.action, 1, last)
                if pressed.up then
                    state.action = math.max(1, state.action - 1)
                elseif pressed.down then
                    state.action = math.min(last, state.action + 1)
                elseif pressed.left and state.action == 2 and atKeeper then
                    state.take = math.max(1, state.take - 1)
                elseif pressed.right and state.action == 2 and atKeeper then
                    state.take = math.min(#TAKES, state.take + 1)
                elseif pressed.left then
                    state.stashZone = "cards"
                elseif pressed.accept and is_locked(d) then
                    -- nothing can be done with a drug that is still locked
                elseif pressed.accept and state.action == last then
                    return { sell_toggle = d }
                elseif pressed.accept and state.action == 1 and can and d.carried > 0 and d.amount < CAPACITY then
                    state.stashZone = "cards"
                    return { deposit = d }
                elseif pressed.accept and state.action == 2 and can and d.amount > 0 then
                    local n = TAKES[state.take]
                    return { withdraw = d, grams = if n == 0 then d.amount else math.min(n, d.amount) }
                end
            else
                local i = state.drug
                if pressed.accept then
                    -- Enter on a card: its quick actions
                    state.stashZone, state.action = "actions", 1
                elseif pressed.left and (i - 1) % COLS > 0 then
                    i -= 1
                elseif pressed.right and (i - 1) % COLS < COLS - 1 and i < #drugs then
                    i += 1
                elseif pressed.down and i + COLS <= #drugs then
                    i += COLS
                elseif pressed.down and (i - 1) // COLS < (#drugs - 1) // COLS then
                    i = #drugs -- the last row is shorter: its last card
                elseif pressed.up and i - COLS >= 1 then
                    i -= COLS
                elseif pressed.up then
                    state.stashZone = "view" -- above the first row: the switch of the chart
                elseif pressed.home then
                    i = 1
                elseif pressed.last then
                    i = #drugs
                end
                state.drug = i
            end
            return nil
        end
        local gang = gangs[state.gang]
        if state.zone == "gangs" then
            local to = list_keys(state.gang, #gangs, pressed)
            if to ~= state.gang then
                state.gang = to
                state.place = 1
            elseif (pressed.right or pressed.accept) and #gang.places > 0 then
                state.zone = "places"
                state.place = math.clamp(state.place, 1, #gang.places)
            elseif pressed.back then
                Screen.close()
                return { closed = true }
            end
        elseif state.zone == "places" then
            state.place = list_keys(state.place, #gang.places, pressed)
            if pressed.left or pressed.back then
                state.zone = "gangs"
            elseif pressed.accept then
                -- Menu: what can be done with the focused place
                local place = gang.places[state.place]
                local items = { { id = "gps", label = "Set GPS", enabled = true } }
                local info = if Screen.inspect then Screen.inspect(place) else nil
                if info and info.kind == "capture" then
                    table.insert(items, { id = "capture", label = "Capture this turf", enabled = info.enabled == true, note = info.note })
                elseif info and info.kind == "abandon" then
                    table.insert(items, { id = "keeper", label = "Put the keeper here", enabled = info.keeper == true, note = info.keeper_note })
                    table.insert(items, { id = "abandon", label = "Abandon this base", enabled = true, note = info.note })
                end
                state.menu = { place = place, items = items, index = 1 }
                state.zone = "menu"
            end
        elseif state.zone == "menu" then
            local menu = state.menu
            local step = if pressed.up then -1 elseif pressed.down then 1 else 0
            local to = menu.index + step
            while step ~= 0 and menu.items[to] ~= nil and not menu.items[to].enabled do
                to += step -- disabled items are skipped, as in React Aria
            end
            if step ~= 0 and menu.items[to] ~= nil then
                menu.index = to
            end
            if pressed.back or pressed.left then
                state.menu, state.zone = nil, "places"
            elseif pressed.accept then
                local item = menu.items[menu.index]
                state.menu, state.zone = nil, "places"
                if item.id == "gps" then
                    return { waypoint = menu.place }
                elseif item.id == "keeper" then
                    return { keeper_here = menu.place }
                elseif item.id == "capture" then
                    if baseName == nil then
                        return { capture = menu.place }
                    end
                    state.dialog = {
                        title = "Move your base?",
                        body = "You can hold one base only. " .. baseName .. " goes back to its gang.",
                        confirm = "Move base",
                        request = { capture = menu.place },
                        index = 1,
                    }
                    state.zone = "dialog"
                elseif item.id == "abandon" then
                    state.dialog = {
                        title = "Abandon this base?",
                        body = menu.place.name .. " goes back to its gang, and the gang returns.",
                        confirm = "Abandon",
                        request = { abandon = true },
                        index = 1,
                    }
                    state.zone = "dialog"
                end
            end
        else
            local dialog = state.dialog
            if pressed.left then
                dialog.index = 1
            elseif pressed.right then
                dialog.index = 2
            end
            if pressed.back or (pressed.accept and dialog.index == 1) then
                state.dialog, state.zone = nil, "places"
            elseif pressed.accept then
                state.dialog, state.zone = nil, "places"
                return dialog.request
            end
        end
        return nil
    end

    -- Drawing -------------------------------------------------------------
    -- The type scale (see `style` in Screen.draw).
    Screen.type = {
        h1 = { size = 44, weight = 2 }, -- the big figure: the level
        h2 = { size = 32, weight = 4 }, -- the title of the menu, a rank, an amount
        h3 = { size = 27, weight = 2 }, -- the title of a panel
        h4 = { size = 24, weight = 2 }, -- a figure on a card, the selected tab
        h5 = { size = 20, weight = 3 }, -- a button, the title of a line
        h6 = { size = 17, weight = 3 }, -- the name on a card, a small button
        subtitle = { size = 22, weight = false }, -- a tab, the heading of a side panel
        body = { size = 17, weight = false },
        bodyStrong = { size = 17, weight = 2 }, -- a value beside its label
        small = { size = 14, weight = false },
        smallStrong = { size = 14, weight = 2 },
        caption = { size = 13, weight = false },
        overline = { size = 13, weight = 2 }, -- SELLERS, DRUGS, LEVEL
    }
    local fonts = {}
    local loaded = {} -- the fonts that did load: { px, bold, id }
    local function font(ui, px: number, bold: any)
        if not ui.load_font then
            return nil
        end
        -- bold: false Regular, true SemiBold, 2 Bold, 3 Black, 4 ExtraBold
        local key = if bold == 4 then 3000 + px elseif bold == 3 then 2000 + px elseif bold == 2 then 1000 + px elseif bold then -px else px
        if fonts[key] == nil then
            local file = if bold == 4 then "Montserrat-ExtraBold.ttf" elseif bold == 3 then "Montserrat-Black.ttf"
                elseif bold == 2 then "Montserrat-Bold.ttf" elseif bold then "Montserrat-SemiBold.ttf" else "Montserrat-Regular.ttf"
            local ok, id = pcall(ui.load_font, "LCFonts/" .. file, px)
            if not (ok and id) and (bold == 3 or bold == 4) then
                -- an older LCFonts folder has no Black: Bold stands in
                ok, id = pcall(ui.load_font, "LCFonts/Montserrat-Bold.ttf", px)
            end
            if ok and id then
                fonts[key] = id
                table.insert(loaded, { px = px, bold = bold, id = id })
            else
                -- The font did not load (VISE seems to hold a limited number of
                -- them): the nearest size that did load stands in, the same weight
                -- first, rather than the engine's small default face.
                Screen.fontMisses = (Screen.fontMisses or 0) + 1
                Screen.fontMissed = string.format("%s at %d px, after %d fonts", file, px, #loaded)
                local best, score = nil, math.huge
                for _, f in ipairs(loaded) do
                    local d = math.abs(f.px - px) + (if f.bold == bold then 0 else 0.5)
                    if d < score then
                        best, score = f.id, d
                    end
                end
                fonts[key] = best or false
            end
        end
        return fonts[key] or nil
    end

    local function distance(place): string?
        local p = state.player
        if not p then
            return nil
        end
        local d = math.sqrt((place.x - p[1]) ^ 2 + (place.y - p[2]) ^ 2)
        if d < 950 then
            return string.format("%d m", math.floor(d / 10 + 0.5) * 10)
        end
        return string.format("%.1f km", d / 1000)
    end

    function Screen.draw(ui)
        if not state.open and #state.toasts == 0 then
            return
        end
        local sw, sh = ui.viewport_size()
        if not sw or sw < 320 or sh < 200 then
            return
        end
        local scale = math.min(sw / W, sh / H) * 0.92
        local left, top = (sw - W * scale) / 2, (sh - H * scale) / 2

        -- While a shop is open the panel is not drawn: only the shop's list is.
        local quiet = state.open and state.shop ~= nil
        local function rect(x, y, w, h, c, radius, alpha)
            if quiet then
                return
            end
            ui.draw_rect(left + x * scale, top + y * scale, w * scale, h * scale, c[1], c[2], c[3], alpha or 1, (radius or 0) * scale)
        end
        local function line(x1, y1, x2, y2, c, thick, alpha)
            if quiet then
                return
            end
            ui.draw_line(left + x1 * scale, top + y1 * scale, left + x2 * scale, top + y2 * scale, c[1], c[2], c[3], alpha or 1, math.max(1, (thick or 1) * scale))
        end
        -- The type scale, as on the web: every text on screen is set in one of
        -- these styles, and each style is one font for VISE (which holds a
        -- limited number of them). Sizes are in the panel's units; weights are
        -- false Regular, true SemiBold, 2 Bold, 3 Black, 4 ExtraBold.
        local TYPE = Screen.type
        -- A call gives a style by name ("h3"), or a size and a weight as before:
        -- those are matched to the style that is nearest.
        local function style(size, bold)
            if type(size) == "string" then
                return TYPE[size] or TYPE.body
            end
            local strong = bold ~= nil and bold ~= false
            if size >= 38 then
                return TYPE.h1
            elseif size >= 30 then
                return TYPE.h2
            elseif size >= 26 then
                return TYPE.h3
            elseif size >= 19 then
                if not strong then
                    return TYPE.subtitle
                end
                return if size >= 23 then TYPE.h4 else TYPE.h5
            elseif size >= 15.5 then
                return if not strong then TYPE.body elseif bold == 3 then TYPE.h6 else TYPE.bodyStrong
            elseif size >= 14 then
                return if strong then TYPE.smallStrong else TYPE.small
            end
            return if strong then TYPE.overline else TYPE.caption
        end
        local function face(size, bold)
            local st = style(size, bold)
            return font(ui, math.clamp(math.floor(st.size * scale + 0.5), 9, 96), st.weight)
        end
        local function width(s, f)
            local ok, w = pcall(ui.measure_text, s, f)
            return if ok and type(w) == "number" and w > 0 then w / scale else #s * 9
        end
        local function fit(s, span, f)
            if width(s, f) <= span then
                return s
            end
            local n = #s
            while n > 1 and width(s:sub(1, n) .. "...", f) > span do
                n -= 1
            end
            return s:sub(1, n) .. "..."
        end
        local function wrap(s, span, f)
            local lines, current = {}, ""
            for word in s:gmatch("%S+") do
                local try = if current == "" then word else current .. " " .. word
                if current ~= "" and width(try, f) > span then
                    table.insert(lines, current)
                    current = word
                else
                    current = try
                end
            end
            if current ~= "" then
                table.insert(lines, current)
            end
            return lines
        end
        -- align: nil left, "right", "center"; `span` is the room the text has
        local function text(s, x, y, c, size, bold, span, align, alpha)
            local f = face(size, bold)
            if span then
                s = fit(s, span, f)
                if align == "right" then
                    x += span - width(s, f)
                elseif align == "center" then
                    x += (span - width(s, f)) / 2
                end
            end
            if quiet then
                return
            end
            ui.draw_text(math.floor(left + x * scale), math.floor(top + y * scale), s, c[1], c[2], c[3], alpha or 1, f)
        end
        -- The item that has the keys: an accent border, flush with it (drawn
        -- before the item, which covers all but the border).
        local BORDER = 2.5
        local function ring(x, y, w, h, radius, _fill)
            rect(x - BORDER, y - BORDER, w + BORDER * 2, h + BORDER * 2, C.focus, radius + BORDER)
        end
        local function circle(x, y, r, c, alpha)
            rect(x - r, y - r, r * 2, r * 2, c, r, alpha)
        end
        -- A button, as a pill, in one of three states: selected (it has the keys
        -- and can be pressed: filled with the accent), not selected (dark, white
        -- text), disabled (dim; a thin outline when the keys are on it all the same).
        local DISABLED = { 0.100, 0.112, 0.136 }
        -- `fill`: the colour of a button that is not selected, where the default
        -- (the panel's) would not show: on a line that has that colour already.
        local function button(label, x, y, w, h, selected, enabled, size, fill)
            local radius = h / 2
            if not enabled then
                if selected then
                    rect(x - 2, y - 2, w + 4, h + 4, C.edge, radius + 2)
                end
                rect(x, y, w, h, DISABLED, radius)
                text(label, x, y + (h - (size or 17) * 1.3) / 2, C.faint, size or 17, 3, w, "center")
            elseif selected then
                rect(x, y, w, h, C.focus, radius)
                text(label, x, y + (h - (size or 17) * 1.3) / 2, C.dark, size or 17, 3, w, "center")
            else
                rect(x, y, w, h, fill or C.row, radius)
                text(label, x, y + (h - (size or 17) * 1.3) / 2, C.text, size or 17, 3, w, "center")
            end
        end

        -- The messages: cards stacked up from the bottom right corner of the
        -- screen, like the game's notices: see-through, a ring in the colour of
        -- the kind with its sign, a title in bold and the text under it.
        local KIND = { good = C.crew, cash = C.crew, bad = { 0.96, 0.36, 0.36 }, warn = { 0.98, 0.78, 0.30 }, skull = { 0.96, 0.36, 0.36 } }
        local NOTICE = { 0.20, 0.19, 0.19 }
        local function toast()
            if #state.toasts == 0 then
                return
            end
            local was = quiet
            quiet = false
            Screen.inToast = true
            local right = (sw - left) / scale - 28
            local y = (sh - top) / scale - 28
            local f = face(16, false)
            for i = #state.toasts, 1, -1 do
                local t = state.toasts[i]
                local lines = wrap(t.text, 300, f)
                local widest = width(t.title, face(17, true))
                for _, l in ipairs(lines) do
                    widest = math.max(widest, width(l, f))
                end
                local w, h = 86 + widest + 26, math.max(78, 46 + #lines * 21 + 14)
                local alpha = math.clamp(t.left / 0.4, 0, 1)
                local x = right - w
                y -= h
                rect(x, y, w, h, NOTICE, 22, 0.82 * alpha)
                -- the ring and its sign
                local c = KIND[t.kind or ""] or C.focus
                local cx, cy = x + 46, y + h / 2
                circle(cx, cy, 27, c, alpha)
                circle(cx, cy, 20, NOTICE, alpha)
                if t.kind == "good" then
                    line(cx - 8, cy + 1, cx - 2, cy + 7, c, 3, alpha)
                    line(cx - 2, cy + 7, cx + 9, cy - 6, c, 3, alpha)
                elseif t.kind == "bad" then
                    line(cx - 7, cy - 7, cx + 7, cy + 7, c, 3, alpha)
                    line(cx - 7, cy + 7, cx + 7, cy - 7, c, 3, alpha)
                elseif t.kind == "skull" then
                    -- a skull (somebody wants the player dead): the head, the jaw,
                    -- two eye sockets, a nose, the gaps between the teeth
                    circle(cx, cy - 3, 10, c, alpha)
                    rect(cx - 6, cy + 3, 12, 8, c, 2.5, alpha)
                    circle(cx - 4, cy - 3, 3, NOTICE, alpha)
                    circle(cx + 4, cy - 3, 3, NOTICE, alpha)
                    line(cx, cy + 1, cx, cy + 4, NOTICE, 2, alpha)
                    line(cx - 2.5, cy + 7, cx - 2.5, cy + 11, NOTICE, 1.5, alpha)
                    line(cx + 2.5, cy + 7, cx + 2.5, cy + 11, NOTICE, 1.5, alpha)
                else
                    local sign = if t.kind == "cash" then "$" elseif t.kind == "warn" then "!" else "i"
                    text(sign, cx - 12, cy - 13, c, 21, true, 24, "center", alpha)
                end
                text(t.title, x + 86, y + (h - 25 - #lines * 21) / 2, C.text, 17, true, nil, nil, alpha)
                for k, l in ipairs(lines) do
                    text(l, x + 86, y + (h - 25 - #lines * 21) / 2 + 25 + (k - 1) * 21, C.text, 16, false, nil, nil, alpha)
                end
                y -= 10
            end
            Screen.inToast = false
            quiet = was
        end
        -- The messages are also shown when the menu is closed.
        if not state.open then
            toast()
            return
        end

        -- Panel
        local px, py, pw, ph = 110, 76, 1220, 748
        rect(-left / scale, -top / scale, sw / scale, sh / scale, C.scrim, 0, 0.55)
        rect(px, py, pw, ph, C.panel, 18)
        text("Leonida Connect", px + 32, py + 22, C.text, 32, 4)
        text(if pad then "RB + D-pad down to close" else "F3 to close", px, py + 32, C.faint, 18, false, pw - 32, "right")

        -- Tabs: the tab list, then the panel of the selected tab
        local tx, ty = px + 32, py + 84
        -- The keys that move between tabs, at both ends of the tab list:
        -- lit when there is a tab to go to, dim while Stash is locked.
        local function key(label, x, lit)
            rect(x, ty - 7, 42, 40, if lit then C.focus else C.card, 12)
            text(label, x, ty + 2, if lit then C.dark else C.faint, 16, 3, 42, "center")
        end
        key(if pad then "LB" else "Q", tx, state.tab ~= ORDER[1])
        key(if pad then "RB" else "E", px + pw - 32 - 42, state.tab ~= ORDER[#ORDER])
        tx += 42 + 20
        for _, i in ipairs(ORDER) do
            local label = TAB[i]
            local on = i == state.tab
            local f = face(24, on)
            local w = width(label, f)
            local disabled = i == 2 and baseName == nil and gangsOn
            text(label, tx, ty - 2, if disabled then C.faint else C.text, 24, if on then true else false, nil, nil, if disabled then 0.7 else 1)
            if on then
                rect(tx, ty + 30, w, 5, C.focus, 1.5)
            end
            tx += w + 26
            if disabled then
                -- the reason stands right after the tab, and the next tab after it
                local why = "Capture a base to unlock"
                text(why, tx - 14, ty + 7, C.faint, 14)
                tx += width(why, face(14, false)) + 12
            end
        end

        local bodyY, bodyH = py + 144, 556

        local function gangs_panel()
            local gang = gangs[state.gang]

            -- ListBox: gangs
            local lx, lw = px + 28, 340
            local rowH, gap = 50, 5
            for i, g in ipairs(gangs) do
                local y = bodyY + (i - 1) * (rowH + gap)
                local selected = i == state.gang
                if selected and state.zone == "gangs" then
                    ring(lx, y, lw, rowH, 12, C.panel)
                end
                rect(lx, y, lw, rowH, if not selected then C.card elseif state.zone == "gangs" then C.panel else C.rowOn, 12)
                circle(lx + 30, y + rowH / 2, 8, g.color)
                text(g.name, lx + 52, y + 6, C.text, 18, 3, lw - 110)
                text(g.home, lx + 52, y + 28, C.muted, 15, false, lw - 110)
                text(tostring(#g.places), lx, y + 14, if selected then C.text else C.muted, 18, true, lw - 20, "right")
            end

            -- Map
            local mx, mw = lx + lw + 24, 420
            rect(mx, bodyY, mw, bodyH, C.well, 12)
            local pad = 22
            local k = math.min((mw - pad * 2) / (maxX - minX), (bodyH - pad * 2) / (maxY - minY))
            local ox = mx + mw / 2 - (minX + maxX) / 2 * k
            local oy = bodyY + bodyH / 2 + (minY + maxY) / 2 * k
            for _, s in ipairs(strips) do
                rect(ox + s[1] * k, oy - s[2] * k, s[3] * k, STRIP * k + 0.5, C.land)
            end
            for _, loop in ipairs(Data.coast) do
                for i = 3, #loop, 2 do
                    line(ox + loop[i - 2] * k, oy - loop[i - 1] * k, ox + loop[i] * k, oy - loop[i + 1] * k, C.coast, 1.2)
                end
            end
            for i, g in ipairs(gangs) do
                if i ~= state.gang then
                    for _, p in ipairs(g.places) do
                        circle(ox + p.x * k, oy - p.y * k, 3.5, g.color, 0.38)
                    end
                end
            end
            local focused = if state.zone ~= "gangs" then gang.places[state.place] else nil
            for _, p in ipairs(gang.places) do
                if p ~= focused then
                    circle(ox + p.x * k, oy - p.y * k, 8, C.well)
                    circle(ox + p.x * k, oy - p.y * k, 6, gang.color)
                end
            end
            -- The base is a square, whichever gang is selected.
            if baseName and state.gang ~= 1 then
                local base = gangs[1].places[1]
                if base then
                    rect(ox + base.x * k - 7, oy - base.y * k - 7, 14, 14, C.well, 4)
                    rect(ox + base.x * k - 5, oy - base.y * k - 5, 10, 10, C.crew, 2.5)
                end
            end
            if state.player then
                local ux, uy = ox + state.player[1] * k, oy - state.player[2] * k
                if ux > mx + 6 and ux < mx + mw - 6 and uy > bodyY + 6 and uy < bodyY + bodyH - 6 then
                    circle(ux, uy, 6, C.well)
                    circle(ux, uy, 4, C.you)
                    text("You", ux + 9, uy - 9, C.muted, 14, true)
                end
            end
            if focused then
                local fx, fy = ox + focused.x * k, oy - focused.y * k
                circle(fx, fy, 13, C.focus)
                circle(fx, fy, 11, C.well)
                circle(fx, fy, 7, gang.color)
                local f = face(15, true)
                local w = math.min(width(focused.name, f), 290) + 16
                local bx = math.clamp(fx - w / 2, mx + 6, mx + mw - w - 6)
                local by = if fy - 44 > bodyY + 6 then fy - 44 else fy + 18
                rect(bx, by, w, 26, C.rowOn, 6)
                text(focused.name, bx + 8, by + 5, C.text, 15, true, w - 16)
            end
            text("Leonida", mx + 16, bodyY + 12, C.faint, 15, true)

            -- Details: the selected gang, then the ListBox of its places
            local dx, dw = mx + mw + 24, px + pw - 28 - (mx + mw + 24)
            text(gang.name, dx, bodyY - 2, C.text, 28, true, dw)
            text(if state.gang == 1 then (if baseName then "Your base" else "No base yet") else gang.kind .. "  /  " .. gang.home, dx, bodyY + 36, C.muted, 17, false, dw)
            line(dx, bodyY + 70, dx + dw, bodyY + 70, C.line, 1)
            text(string.format("PLACES  %d", #gang.places), dx, bodyY + 82, C.faint, 14, true)
            local placeH, placeGap = 33, 4
            for i, p in ipairs(gang.places) do
                local y = bodyY + 108 + (i - 1) * (placeH + placeGap)
                local on = state.zone ~= "gangs" and i == state.place
                if on and state.zone == "places" then
                    ring(dx, y, dw, placeH, 9, C.panel)
                end
                rect(dx, y, dw, placeH, if not on then C.card elseif state.zone == "places" then C.panel else C.rowOn, 9)
                circle(dx + 16, y + placeH / 2, 4, gang.color)
                local far = distance(p)
                if p.name == baseName then
                    far = "BASE"
                end
                text(p.name, dx + 30, y + 8, C.text, 15, on, dw - (if far then 90 else 42))
                if far then
                    text(far, dx, y + 9, C.muted, 14, false, dw - 12, "right")
                end
            end
            local note = nil
            if state.gang == 1 and baseName == nil then
                note = "Clear a gang out of one of its places, stay there, then choose Capture this turf in the list of that gang."
            elseif state.gang == 1 and baseStatus == "secure" then
                note = "Secure. The gang will not come back here."
            elseif state.gang == 1 and baseStatus == "occupied" then
                note = "The gang is back. Clear the place out again to secure it."
            elseif state.gang == 1 and baseStatus == "unlinked" then
                note = "No game hideout was found at this place, so enemies cannot be kept out of it."
            elseif #gang.places == 0 then
                note = "No place left."
            end
            if note then
                local ny = bodyY + 108 + #gang.places * (placeH + placeGap) + (if #gang.places > 0 then 10 else 0)
                for i, l in ipairs(wrap(note, dw, face(16, false))) do
                    text(l, dx, ny + (i - 1) * 23, C.muted, 16)
                end
            end

            -- Menu: a popover under the focused place
            local menu = state.menu
            if menu then
                local itemH = 36
                local mh = 12
                for _, item in ipairs(menu.items) do
                    mh += itemH + (if item.note then 18 else 0)
                end
                local my = bodyY + 108 + (state.place - 1) * (placeH + placeGap) + placeH + 8
                if my + mh > bodyY + bodyH then
                    my = bodyY + 108 + (state.place - 1) * (placeH + placeGap) - mh - 8
                end
                local mxx, mww = dx + 24, dw - 24
                rect(mxx - 1, my - 1, mww + 2, mh + 2, C.line, 13)
                rect(mxx, my, mww, mh, C.card, 12)
                local iy = my + 6
                for i, item in ipairs(menu.items) do
                    local h = itemH + (if item.note then 18 else 0)
                    -- the item that has the keys is filled like a selected button
                    local lit = i == menu.index and item.enabled
                    if i == menu.index then
                        rect(mxx + 8, iy + 2, mww - 16, h - 4, if lit then C.focus else C.row, math.min(16, (h - 4) / 2))
                    end
                    text(item.label, mxx + 22, iy + 8, if lit then C.dark elseif item.enabled then C.text else C.faint, 16, 3, mww - 44)
                    if item.note then
                        text(item.note, mxx + 22, iy + 30, if lit then C.dark else C.muted, 13, false, mww - 44)
                    end
                    iy += h
                end
            end
        end

        -- The Stash tab: what the stash holds as a ring chart, the actions,
        -- and one card per drug with a ring that fills up to the capacity.
        local function grams(n)
            if n >= 1000 then
                local kg = n / 1000
                return if kg == math.floor(kg) then string.format("%dkg", kg) else string.format("%.1fkg", kg)
            end
            return string.format("%dg", n)
        end
        -- A stroke along a circle, clockwise from the top, between two shares
        -- (0..1) of the turn. `shade(t)` gives the colour at share t of the stroke.
        local function arc(cx, cy, radius, thick, from, to, shade)
            local steps = math.max(2, math.ceil((to - from) * 56))
            local span = (to - from) / steps
            local sx, sy = left + cx * scale, top + cy * scale
            local rr, tt = radius * scale, math.max(1, thick * scale)
            for i = 0, steps - 1 do
                local a0 = (from + span * i) * 2 * math.pi
                local a1 = (from + span * (i + 1.25)) * 2 * math.pi -- a little past, so the pieces join
                if i == steps - 1 then
                    a1 = to * 2 * math.pi
                end
                local c = shade((i + 0.5) / steps)
                ui.draw_line(sx + math.sin(a0) * rr, sy - math.cos(a0) * rr, sx + math.sin(a1) * rr, sy - math.cos(a1) * rr,
                    c[1], c[2], c[3], 1, tt)
            end
        end
        local function plain(c)
            return function()
                return c
            end
        end
        -- From a dark shade of the drug's colour to a light one.
        local function gradient(c)
            return function(t)
                local k = 0.30 + 0.70 * t
                local lift = 0.18 * t
                return { c[1] * k + lift * (1 - c[1]), c[2] * k + lift * (1 - c[2]), c[3] * k + lift * (1 - c[3]) }
            end
        end
        -- A small picture for each drug, made of a few shapes, in a box of side
        -- `size` centred on cx, cy.
        local function icon(id, cx, cy, size, c)
            local u = size / 10
            local function box(x, y, w, h, radius, col, alpha)
                rect(cx + x * u, cy + y * u, w * u, h * u, col or c, (radius or 0) * u, alpha)
            end
            local function stroke(x1, y1, x2, y2, thick)
                line(cx + x1 * u, cy + y1 * u, cx + x2 * u, cy + y2 * u, c, (thick or 1) * u)
            end
            if id == "weed" then -- a leaf: seven blades fanned from the stem
                for _, b in ipairs({ { 0, -5, 1.5 }, { -2.6, -3.9, 1.3 }, { 2.6, -3.9, 1.3 }, { -4.4, -1.4, 1.1 }, { 4.4, -1.4, 1.1 },
                    { -3.2, 1.2, 0.9 }, { 3.2, 1.2, 0.9 } }) do
                    stroke(0, 2, b[1], b[2], b[3])
                end
                stroke(0, 2, 0, 4.6, 0.7)
            elseif id == "cocaine" then -- a wrapped brick
                box(-4.5, -3, 9, 6, 1)
                box(-0.6, -3, 1.2, 6, 0, C.card)
                box(-4.5, -0.5, 9, 1, 0, C.card)
            elseif id == "crystal" then -- a shard
                stroke(0, -5, 3.4, -1, 1)
                stroke(3.4, -1, 0, 5, 1)
                stroke(0, 5, -3.4, -1, 1)
                stroke(-3.4, -1, 0, -5, 1)
                stroke(-3.4, -1, 3.4, -1, 0.7)
                stroke(0, -5, 0, 5, 0.7)
            elseif id == "ecstasy" then -- a scored tablet
                box(-4, -4, 8, 8, 4)
                box(-4, -0.5, 8, 1, 0, C.card)
            elseif id == "acid" then -- a sheet of four tabs
                box(-4.2, -4.2, 3.9, 3.9, 0.6)
                box(0.3, -4.2, 3.9, 3.9, 0.6)
                box(-4.2, 0.3, 3.9, 3.9, 0.6)
                box(0.3, 0.3, 3.9, 3.9, 0.6)
            elseif id == "shrooms" then -- a mushroom
                box(-4.6, -4, 9.2, 4.6, 2.3)
                box(-4.6, -1.6, 9.2, 2.2, 0)
                box(-1.1, 0.6, 2.2, 4.2, 0.8)
            elseif id == "percocets" then -- a capsule
                box(-5, -2, 10, 4, 2)
                box(-0.4, -2, 0.8, 4, 0, C.card)
            elseif id == "anabolics" then -- a vial
                box(-2.4, -2.6, 4.8, 7.4, 0.8)
                box(-1.5, -4.8, 3, 1.6, 0.4)
                box(-2.4, 0.2, 4.8, 1, 0, C.card)
            elseif id == "drank" then -- a cup with a straw
                box(-3.4, -2.6, 6.8, 1.4, 0.4)
                box(-2.8, -0.8, 5.6, 5.6, 1)
                stroke(1, -2.6, 2.6, -5.2, 0.8)
            else -- a vape cartridge
                box(-1.5, -2.2, 3, 7, 0.6)
                box(-0.8, -5, 1.6, 2.4, 0.4)
                box(-1.5, 2.4, 3, 0.8, 0, C.card)
            end
        end

        local function drugs_panel()
            local x0 = px + 28
            local sideW, gap = 236, 14
            local w0 = pw - 56 - sideW - 20 -- the cards' column; the actions stand beside it
            local fullH = py + ph - 22 - bodyY
            local total, onYou = 0, 0
            for _, d in ipairs(drugs) do
                total += d.amount
                onYou += d.carried
            end

            -- What the pockets or the stash hold (state.stashView): a ring split by
            -- drug, and the figures
            local inStash = state.stashView == "stash"
            local function held_of(d)
                return if inStash then d.amount else d.carried
            end
            local shown = if inStash then total else onYou
            local topH = 136
            local cw = w0
            rect(x0, bodyY, cw, topH, C.card, 12)
            local dcx, dcy, dr = x0 + 84, bodyY + topH / 2, 46
            arc(dcx, dcy, dr, 14, 0, 1, plain(C.track))
            local held = {}
            for _, d in ipairs(drugs) do
                if held_of(d) > 0 then
                    table.insert(held, d)
                end
            end
            table.sort(held, function(a, b)
                return held_of(a) > held_of(b)
            end)
            local at = 0
            for _, d in ipairs(held) do
                local share = held_of(d) / shown
                local gapShare = if #held > 1 then 0.008 else 0
                if share > gapShare * 2 then
                    arc(dcx, dcy, dr, 14, at + gapShare, at + share - gapShare, plain(d.color))
                end
                at += share
            end
            text(grams(shown), dcx - 40, dcy - 13, C.text, 20, 2, 80, "center")
            -- up to ten drugs, in two columns of five
            local swW = 92 -- the switch, on the right of the card
            local tx0, colW = x0 + 176, (cw - 176 - 22 - 28 - swW - 22) / 2
            for c = 0, if #held > 5 then 1 else 0 do
                local cx = tx0 + c * (colW + 28)
                text("Label", cx + 20, bodyY + 10, C.faint, 12, false)
                text(if inStash then "In stash" else "On you", cx, bodyY + 10, C.faint, 12, false, colW - 58, "right")
                text("%", cx, bodyY + 10, C.faint, 12, false, colW, "right")
                line(cx, bodyY + 28, cx + colW, bodyY + 28, C.line, 1)
            end
            if #held == 0 then
                text(if inStash then "The stash is empty." else "You carry nothing.", tx0, bodyY + 40, C.muted, 15)
            end
            for i, d in ipairs(held) do
                local cx = tx0 + ((i - 1) // 5) * (colW + 28)
                local y = bodyY + 34 + ((i - 1) % 5) * 20
                circle(cx + 6, y + 9, 4.5, d.color)
                text(d.name, cx + 20, y, C.text, 14, false, colW - 150)
                text(grams(held_of(d)), cx, y, C.text, 14, true, colW - 58, "right")
                text(string.format("%.1f%%", held_of(d) / shown * 100), cx, y, C.muted, 14, false, colW, "right")
            end

            -- the switch: two choices one above the other, the chosen one lit;
            -- a ring around it when the arrows are on it (Up from the first row)
            do
                local sx, sy, sh = x0 + cw - 22 - swW, bodyY + 24, 40
                if state.stashZone == "view" then
                    rect(sx - 7, sy - 7, swW + 14, sh * 2 + 8 + 14, C.focus, 17)
                    rect(sx - 4, sy - 4, swW + 8, sh * 2 + 8 + 8, C.card, 14)
                end
                for k, label in ipairs({ "On you", "Stash" }) do
                    local on = (k == 2) == inStash
                    local y = sy + (k - 1) * (sh + 8)
                    rect(sx, y, swW, sh, if on then C.focus else C.track, 12)
                    text(label, sx, y + 11, if on then C.dark else C.muted, 14, if on then 3 else false, swW, "center")
                end
            end

            -- The quick actions of the selected drug, in a panel of their own on the side
            local sel = drugs[state.drug]
            local ax = x0 + w0 + 20
            rect(ax, bodyY, sideW, fullH, C.card, 12)
            text("Quick actions", ax + 18, bodyY + 16, C.text, 22, false)
            rect(ax + 18, bodyY + 52, 4, 17, sel.color, 2)
            text(sel.name, ax + 30, bodyY + 51, C.text, 15, 3, sideW - 48)
            local fits = sel.carried > 0 and sel.amount < CAPACITY
            local can = atKeeper and not working and fits and not is_locked(sel)
            local focusActions = state.stashZone == "actions"
            local labels = { "Deposit in stash" } -- selling is done from the Orders tab
            local bh = 42
            for i, label in ipairs(labels) do
                local by = bodyY + 86 + (i - 1) * (bh + 12)
                local enabled = i == 1 and can
                button(label, ax + 16, by, sideW - 32, bh, focusActions and state.action == i, enabled)
            end
            -- with the keeper: a quantity, and the button that takes it out of the stash
            local noteY = bodyY + 86 + 1 * (bh + 12) + 10
            local onTake = focusActions and state.action == 2 and atKeeper
            local takeN = TAKES[math.clamp(state.take, 1, #TAKES)]
            local takeLabel = if takeN == 0 then "all" else grams(takeN)
            if atKeeper then
                local qy = bodyY + 86 + bh + 22
                line(ax + 18, qy - 10, ax + sideW - 18, qy - 10, C.line, 1)
                text("Quantity", ax + 18, qy + 2, C.muted, 14, false)
                text("<  " .. takeLabel .. "  >", ax + 18, qy, if onTake then C.text else C.muted, 16, 2, sideW - 36, "right")
                button("Withdraw " .. takeLabel, ax + 16, qy + 34, sideW - 32, bh, onTake, atKeeper and not working and sel.amount > 0 and not is_locked(sel))
                noteY = qy + 34 + bh + 22
            end
            -- for sale or not: buyers only ask for the drugs that are
            local onSell = focusActions and state.action == (if atKeeper then 3 else 2)
            do
                local sy = noteY - 10
                button(if sel.selling then "For sale: yes" else "For sale: no", ax + 16, sy, sideW - 32, bh, onSell, not is_locked(sel))
                noteY = sy + bh + 16
            end
            local note = if working then "The keeper is putting it away."
                elseif onSell and is_locked(sel) then locked_why(sel)
                elseif onSell and sel.selling then "Buyers ask for " .. sel.name .. ". " .. accept_name() .. " takes it off your orders."
                elseif onSell then "No buyer asks for " .. sel.name .. ". " .. accept_name() .. " puts it back on your orders."
                elseif onTake and is_locked(sel) then locked_why(sel)
                elseif onTake and sel.amount == 0 then "The stash holds no " .. sel.name .. "."
                elseif onTake then "Left and right set the quantity. Takes " .. sel.name .. " out of the stash, onto you."
                elseif state.stashZone == "view" then "Left and right switch the chart between what you carry and your stash."
                elseif is_locked(sel) then locked_why(sel)
                elseif not focusActions then accept_name() .. " on a drug opens its quick actions."
                elseif not carriedKnown then "The game does not say what you carry."
                elseif not atKeeper and not gangsOn then "Go to one of your lockers to store or take out."
                elseif not atKeeper and baseName == nil then "There is no place to store what you carry yet."
                elseif not atKeeper then "Talk to the keeper at your base to store what you carry."
                elseif sel.carried == 0 then "You carry no " .. sel.name .. "."
                elseif not fits then "The stash is full of " .. sel.name .. "."
                else "Stores the " .. sel.name .. " you carry."
            for i, l in ipairs(wrap(note, sideW - 36, face(14, false))) do
                text(l, ax + 18, noteY + (i - 1) * 20, C.muted, 14)
            end

            -- One card per drug, three to a row. Two rows show at a time: the
            -- list moves by whole rows so that the selected card is always in view.
            local COLS = 3
            local SHOWN = 2
            local rows = math.ceil(#drugs / COLS)
            local gy = bodyY + topH + gap
            local cardW = (w0 - gap * (COLS - 1)) / COLS
            local cardH = (fullH - topH - gap * SHOWN) / SHOWN
            local selRow = (state.drug - 1) // COLS
            scrollTop = math.clamp(scrollTop, math.max(0, selRow - SHOWN + 1), math.min(selRow, math.max(0, rows - SHOWN)))
            for i, d in ipairs(drugs) do
                local col, row = (i - 1) % COLS, (i - 1) // COLS - scrollTop
                if row >= 0 and row < SHOWN then
                    local x, y = x0 + col * (cardW + gap), gy + row * (cardH + gap)
                    -- the selected card keeps its ring while its quick actions have the keys
                    if i == state.drug and state.stashZone ~= "view" then
                        ring(x, y, cardW, cardH, 12, C.panel)
                    end
                    rect(x, y, cardW, cardH, C.card, 12)
                    local rr = 56
                    local rcx, rcy = x + 78, y + cardH / 2 + 18
                    arc(rcx, rcy, rr, 14, 0, 1, plain(C.track))
                    -- (1.2.7) The ring follows the chart above. Stash: how full this
                    -- drug's room in the stash is. On you: its share of all that the
                    -- player carries (there is no limit to what he carries), the same
                    -- figure as the % of the chart.
                    if inStash then
                        local share = math.clamp(d.amount / CAPACITY, 0, 1)
                        if d.amount > 0 and not is_locked(d) then
                            arc(rcx, rcy, rr, 14, 0, math.max(share, 0.03), gradient(d.color))
                        end
                    elseif d.carried > 0 and onYou > 0 then
                        arc(rcx, rcy, rr, 14, 0, math.max(d.carried / onYou, 0.03), gradient(d.color))
                    end
                    circle(rcx, rcy, rr - 13, C.panel)
                    local locked = is_locked(d)
                    icon(d.id, rcx, rcy, 46, if locked then C.faint else C.icon)
                    -- top right: the price level as five dollar signs, then the price of a gram
                    local per = tostring(math.floor(d.price * (1 + (if profile then profile.bonus else 0)) + 0.5)) .. "$/g"
                    local perW = width(per, face(12, false))
                    local signW = width("$", face(15, 3))
                    local priceX = x + cardW - 16 - perW - 7 - signW * 5
                    rect(x + 16, y + 15, 4, 21, d.color, 2, if locked then 0.35 else 1) -- the drug's colour, beside its name
                    text(d.short or d.name, x + 30, y + 14, if locked then C.faint else C.text, 17, 3, priceX - (x + 30) - 8)
                    local tx, tw2 = x + 160, cardW - 160 - 10
                    if not locked and not d.selling then
                        text("NOT FOR SALE", x + 30, y + 38, KIND.warn, 12, 2)
                    end
                    -- a locked card is the same card, dimmed, under a label
                    local dim = if locked then 0.3 else 1
                    text("On you", tx, y + 62, C.text, 15, false, nil, nil, dim)
                    text(if carriedKnown then grams(d.carried) else "?", tx, y + 80, C.text, 24, 2, tw2, nil, dim)
                    text("In the stash", tx, y + 126, C.text, 15, false, nil, nil, dim)
                    text(grams(d.amount), tx, y + 144, C.text, 24, 2, tw2, nil, dim)
                    text("/ " .. grams(CAPACITY), tx + width(grams(d.amount), face(24, 2)) + 6, y + 152, C.muted, 15, false, nil, nil, dim)
                    if locked then
                        local l1, l2 = "Locked", if level_short(d) then "Level " .. tostring(d.unlock or 1) else "Sold by " .. unlock_name(d)
                        local lw2 = math.min(cardW - 24, math.max(width(l1, face(16, 3)), width(l2, face(13, false))) + 44)
                        local lh = 58
                        local lx2, ly = x + (cardW - lw2) / 2, y + (cardH - lh) / 2 + 10
                        rect(lx2, ly, lw2, lh, C.panel, 12, 0.94)
                        text(l1, lx2, ly + 10, C.text, 16, 3, lw2, "center")
                        text(l2, lx2 + 10, ly + 33, C.muted, 13, false, lw2 - 20, "center")
                    end
                    for k = 1, 5 do
                        text("$", priceX + (k - 1) * signW, y + 15, if k <= d.tier and not locked then C.text else C.faint, 15, 3)
                    end
                    text(per, x + cardW - 16 - perW, y + 18, if locked then C.faint else C.muted, 12, false)
                end
            end
            -- the scroll bar, between the cards and the quick actions
            if rows > SHOWN then
                local trackH = SHOWN * cardH + (SHOWN - 1) * gap
                local barH = trackH * SHOWN / rows
                local bx = x0 + w0 + 8
                rect(bx, gy, 4, trackH, C.track, 2)
                rect(bx, gy + (trackH - barH) * scrollTop / (rows - SHOWN), 4, barH, C.muted, 2)
            end
        end

        -- The Profile tab: the level, what was earned, and the ladder of levels
        local function profile_panel()
            local p = profile
            local x0, fullH = px + 28, py + ph - 22 - bodyY
            if p == nil then
                text("No profile yet", x0, bodyY + 10, C.muted, 18)
                return
            end
            local leftW, gap = 560, 14
            -- the level card: the level, and the next one, which is bought
            local cardH = 250
            rect(x0, bodyY, leftW, cardH, C.card, 12)
            -- the way to the next level: what was earned since this one, of what the next one asks
            local share = 1
            if p.next ~= nil then
                local from = p.from or 0
                share = math.clamp((p.earned - from) / math.max(1, p.next.cost - from), 0, 1)
            end
            local cx, cy, rr = x0 + 125, bodyY + cardH / 2, 84
            arc(cx, cy, rr, 16, 0, 1, plain(C.track))
            if share > 0 then
                arc(cx, cy, rr, 16, 0, math.max(share, 0.02), plain(C.focus))
            end
            text("LEVEL", cx - 60, cy - 36, C.muted, 13, true, 120, "center")
            text(tostring(p.level), cx - 60, cy - 20, C.text, 44, 2, 120, "center")
            local tx2, tw = x0 + 250, leftW - 250 - 22
            text("Your rank", tx2, bodyY + 26, C.muted, 14, false)
            text(p.name, tx2, bodyY + 44, C.text, 34, 2, tw)
            text(string.format("Buyers pay +%d%%", math.floor(p.bonus * 100 + 0.5)), tx2, bodyY + 90, C.text, 16, true)
            if p.next ~= nil then
                -- levels are earned: the bar fills with the money the deals pay
                text(string.format("Next: %s, at %s earned", p.next.name, money(p.next.cost)), tx2, bodyY + 128, C.muted, 14, false, tw)
                rect(tx2, bodyY + 158, tw, 8, C.track, 4)
                if share > 0 then
                    rect(tx2, bodyY + 158, math.max(8, tw * share), 8, C.focus, 4)
                end
                text(money(p.earned) .. " earned", tx2, bodyY + 176, C.text, 14, 2)
                text(money(math.max(0, p.next.cost - p.earned)) .. " to go", tx2, bodyY + 176, C.muted, 14, false, tw, "right")
            else
                text("The top of the ladder.", tx2, bodyY + 128, C.muted, 14, false)
            end
            -- the wallet: what deals paid beyond the pockets' limit, and its one action
            local rowH2 = (fullH - cardH - gap * 2) / 2
            local wy = bodyY + cardH + gap
            rect(x0, wy, leftW, rowH2, C.card, 12)
            text("LC wallet", x0 + 22, wy + 20, C.muted, 14, false)
            text(money(walletNow), x0 + 22, wy + 42, C.text, 34, 2, leftW - 300)
            text("Every deal pays in here. Unlocks are paid from it, then from BuckMe.", x0 + 22, wy + rowH2 - 34, C.faint, 13, false, leftW - 44)
            local bw, bh = 236, 44
            local bx, by = x0 + leftW - bw - 22, wy + 34
            local can = walletNow > 0 and not walletBusy
            button(if walletBusy then "Sending..." else "Transfer to BuckMe", bx, by, bw, bh, state.profileAction == 2, can)
            -- four figures
            local tiles = {
                { "Earned", money(p.earned) },
                { "Deals", tostring(p.deals) },
                { "Sold", grams(p.grams) },
                { "Best deal", money(p.best) },
            }
            local tileW = (leftW - gap * 3) / 4
            local ty2 = wy + rowH2 + gap
            for i, t in ipairs(tiles) do
                local x = x0 + (i - 1) * (tileW + gap)
                rect(x, ty2, tileW, rowH2, C.card, 12)
                text(t[1], x + 14, ty2 + 20, C.muted, 13, false)
                text(t[2], x + 14, ty2 + 42, C.text, 19, 2, tileW - 24)
            end
            if p.top ~= nil then
                for _, d in ipairs(drugs) do
                    if d.id == p.top then
                        rect(x0 + 14, ty2 + rowH2 - 34, 4, 15, d.color, 2)
                        text("Best: " .. (d.short or d.name), x0 + 25, ty2 + rowH2 - 36, C.muted, 12, false, tileW - 34)
                    end
                end
            end
            -- what can be unlocked: the sellers, which are bought one by one, then the
            -- drugs, which come with the levels
            local lx, lw = x0 + leftW + gap, pw - 56 - leftW - gap
            rect(lx, bodyY, lw, fullH, C.card, 12)
            text("Unlocks", lx + 22, bodyY + 18, C.text, 22, false)
            -- The lines share the height of the panel: 70 px apart while they fit,
            -- closer once the lockers are listed under the sellers.
            local lines = #unlocks + #houses
            local room = fullH - 62 - 24 - 14 - (if #houses > 0 then 32 else 0)
            local pitch = math.min(70, math.floor(room / math.max(1, lines)))
            local rowH = pitch - (if pitch >= 70 then 8 else 6)
            local btnH = math.min(38, rowH - 16)
            local nameY, subY = math.floor(rowH * 0.5) - 20, math.floor(rowH * 0.5) + 4
            local function unlock_line(i, y, name, sub, label, can)
                local on = state.profileAction == 2 + i
                if on then
                    ring(lx + 14, y, lw - 28, rowH, 12, C.card)
                end
                rect(lx + 14, y, lw - 28, rowH, C.panel, 12)
                text(name, lx + 32, y + nameY, C.text, 17, 3, lw - 250)
                text(sub, lx + 32, y + subY, C.muted, 13, false, lw - 220)
                button(label, lx + lw - 30 - 150, y + (rowH - btnH) / 2, 150, btnH, on, can, 15, C.card)
            end
            local y = bodyY + 62
            text("SELLERS", lx + 24, y, C.faint, 12, 2)
            y += 24
            for i, u in ipairs(unlocks) do
                -- unlocked: the button shows where he is
                unlock_line(i, y, u.name, "Sells " .. u.sells, if u.open then "Set GPS" elseif u.cost then "Unlock " .. money(u.cost) else "Level " .. tostring(u.level or 1), if u.open then u.x ~= nil else u.cost ~= nil)
                y += pitch
            end
            if #houses > 0 then
                -- the lockers: each one bought adds room to the stash
                y += 10
                text("LOCKERS", lx + 24, y, C.faint, 12, 2)
                y += 22
                for j, h in ipairs(houses) do
                    unlock_line(#unlocks + j, y, h.name, string.format("%s  -  +%s", h.area or "", grams(h.grams)), if h.open then "Set GPS" else "Buy " .. money(h.cost), true)
                    y += pitch
                end
            end
        end

        -- The shop of a seller, over the game: a rail, one line per drug with its
        -- pictogram in the drug's colour (the colour it has in the Stash tab).
        local function shop_list()
            local shop = state.shop
            local n = #shop.items
            local rowH, pillH = 58, 50
            local x = 770
            local y0 = 450 - (n * rowH) / 2
            local pw2 = 436
            -- a light veil, so that the list reads over a bright scene
            rect(x - 54, y0 - 70, pw2 + 40, n * rowH + 70 + 50, C.scrim, 24, 0.4)
            text(string.upper(shop.seller.name), x - 34, y0 - 50, C.text, 22, 3)
            text("<  " .. grams(SIZES[shop.size]) .. "  >", x - 34, y0 - 46, C.text, 16, 2, pw2, "right")
            for i, item in ipairs(shop.items) do
                local d = item.drug
                local cy = y0 + (i - 0.5) * rowH
                local on = i == shop.index
                local locked = is_locked(d)
                rect(x - 34, cy - pillH / 2, pw2, pillH, if on and not locked then C.focus else C.card, pillH / 2, if on then 1 else 0.88)
                if on and locked then
                    rect(x - 34 - 2, cy - pillH / 2 - 2, pw2 + 4, pillH + 4, C.edge, pillH / 2 + 2)
                    rect(x - 34, cy - pillH / 2, pw2, pillH, C.card, pillH / 2)
                end
                local col = if locked then C.faint else d.color
                circle(x - 8, cy, 20, col)
                circle(x - 8, cy, 17, C.card)
                icon(d.id, x - 8, cy, 22, if locked then C.faint else C.icon)
                local ink = if locked then C.faint elseif on then C.dark else C.text
                local price = if locked then "(LOCKED)" else money(Screen.shop_price(item, SIZES[shop.size]))
                text(d.short or d.name, x + 26, cy - 12, ink, 18, 3, pw2 - 60 - 130)
                text(price, x - 34, cy - 12, ink, 18, 2, pw2 - 22, "right")
            end
            if cashNow ~= nil then
                text(money(cashNow) .. " on you   /   LC wallet " .. money(walletNow) .. "   /   BuckMe", x - 34, y0 + n * rowH + 12, C.text, 14, true, pw2, nil, 0.8)
            end
        end

        -- The Orders tab: who wants what, how far, and what it pays (the figures a
        -- dealer of Chinatown Wars shows: market value, the price, the profit).
        local RARE_FROM = 1.25 -- the share of the market price from which an order is rare
        -- (1.2.2) The map of the Orders tab: the land around the player and his
        -- orders, each order a numbered pin, so that he can plan his round.
        -- North is up. Fitted to what there is to show.
        local ROAD = { { 0.40, 0.44, 0.52 }, { 0.27, 0.30, 0.36 }, { 0.20, 0.225, 0.27 } }
        local ROAD_THICK = { 2.2, 1.4, 1 }
        local function orders_map(mx, my, mw, mh, sel)
            rect(mx, my, mw, mh, C.well, 12)
            local pts = {}
            if state.player then
                table.insert(pts, state.player)
            end
            for _, o in ipairs(orders) do
                if o.x ~= nil then
                    table.insert(pts, { o.x, o.y })
                end
            end
            if #pts == 0 then
                text("No orders to show", mx, my + mh / 2 - 10, C.faint, 16, false, mw, "center")
                return
            end
            local x1, x2, y1, y2 = math.huge, -math.huge, math.huge, -math.huge
            for _, q in ipairs(pts) do
                x1, x2, y1, y2 = math.min(x1, q[1]), math.max(x2, q[1]), math.min(y1, q[2]), math.max(y2, q[2])
            end
            local PAD, LEAST = 40, 1200 -- pixels kept free around the points; metres shown at least
            local k = math.min((mw - PAD * 2) / math.max(LEAST, x2 - x1), (mh - PAD * 2) / math.max(LEAST, y2 - y1))
            local ox, oy = mx + mw / 2 - (x1 + x2) / 2 * k, my + mh / 2 + (y1 + y2) / 2 * k
            -- what is drawn stays inside the panel, a little in from its round corners
            local cl, cr, ct, cb = mx + 5, mx + mw - 5, my + 5, my + mh - 5
            local function clipped(ax, ay, bx, by, c, thick, alpha)
                -- Liang-Barsky
                local t0, t1 = 0, 1
                local dxs, dys = bx - ax, by - ay
                for _, e in ipairs({ { -dxs, ax - cl }, { dxs, cr - ax }, { -dys, ay - ct }, { dys, cb - ay } }) do
                    if e[1] == 0 then
                        if e[2] < 0 then
                            return
                        end
                    else
                        local t = e[2] / e[1]
                        if e[1] < 0 then
                            t0 = math.max(t0, t)
                        else
                            t1 = math.min(t1, t)
                        end
                    end
                end
                if t0 < t1 then
                    line(ax + dxs * t0, ay + dys * t0, ax + dxs * t1, ay + dys * t1, c, thick, alpha)
                end
            end
            for _, st in ipairs(strips) do
                local sx, sy, sw, sh = ox + st[1] * k, oy - st[2] * k, st[3] * k, STRIP * k + 0.5
                local ax, bx, ay, by = math.max(sx, cl), math.min(sx + sw, cr), math.max(sy, ct), math.min(sy + sh, cb)
                if bx > ax and by > ay then
                    rect(ax, ay, bx - ax, by - ay, C.land)
                end
            end
            for _, loop in ipairs(Data.coast) do
                for n = 3, #loop, 2 do
                    clipped(ox + loop[n - 2] * k, oy - loop[n - 1] * k, ox + loop[n] * k, oy - loop[n + 1] * k, C.coast, 1.2)
                end
            end
            -- the roads: highways first, then the streets, then the lanes, while
            -- the frame can take more lines; the lanes, then the streets, are left
            -- out as the view gets wider
            if roads == nil then
                roads = load_roads()
            end
            if roads.n > 0 then
                local wx1, wx2 = (cl - ox) / k, (cr - ox) / k
                local wy1, wy2 = (oy - cb) / k, (oy - ct) / k
                local ca, cz = math.floor(wx1 / ROAD_CELL), math.floor(wx2 / ROAD_CELL)
                local ra, rz = math.floor(wy1 / ROAD_CELL), math.floor(wy2 / ROAD_CELL)
                local drawn = 0
                roads.stamp += 1
                local stamp = roads.stamp
                for cls = 0, if k < 0.04 then 0 elseif k < 0.15 then 1 else 2 do -- by how many pixels a metre takes
                    local c, thick = ROAD[cls + 1], ROAD_THICK[cls + 1]
                    for cx = ca, cz do
                        for cy = ra, rz do
                            local cell = roads.cells[cx * 4096 + cy]
                            if cell ~= nil and drawn < Screen.roadsMost then
                                for _, n in ipairs(cell) do
                                    if roads.cls[n] == cls and roads.seen[n] ~= stamp then
                                        roads.seen[n] = stamp
                                        clipped(ox + roads.x1[n] * k, oy - roads.y1[n] * k, ox + roads.x2[n] * k, oy - roads.y2[n] * k, c, thick)
                                        drawn += 1
                                    end
                                end
                            end
                        end
                    end
                end
            end
            -- the shops, bars and homes of the land, as faint dots: they draw the towns
            if Spots ~= nil then
                for n = 1, #Spots - 1, 2 do
                    local qx, qy = ox + Spots[n] * k, oy - Spots[n + 1] * k
                    if qx > cl + 3 and qx < cr - 3 and qy > ct + 3 and qy < cb - 3 then
                        circle(qx, qy, 1.6, C.coast, if roads.n > 0 then 0.3 else 0.55)
                    end
                end
            end
            -- the player's lockers
            for _, h in ipairs(houses) do
                local qx, qy = ox + h.x * k, oy - h.y * k
                if h.open and qx > cl + 8 and qx < cr - 8 and qy > ct + 8 and qy < cb - 8 then
                    rect(qx - 6, qy - 6, 12, 12, C.icon, 3)
                    rect(qx - 3, qy - 1, 6, 2, C.well, 1)
                end
            end
            -- a scale, bottom left: a round number of metres
            do
                local metres = 100
                for _, m in ipairs({ 200, 500, 1000, 2000, 5000 }) do
                    if m * k <= 130 then
                        metres = m
                    end
                end
                local bx, by = mx + 20, my + mh - 22
                local label = if metres >= 1000 then string.format("%d km", metres // 1000) else string.format("%d m", metres)
                rect(bx - 10, by - 13, metres * k + 30 + width(label, face(13, false)), 26, C.well, 8, 0.85)
                line(bx, by, bx + metres * k, by, C.muted, 2)
                line(bx, by - 4, bx, by + 4, C.muted, 2)
                line(bx + metres * k, by - 4, bx + metres * k, by + 4, C.muted, 2)
                text(label, bx + metres * k + 10, by - 9, C.muted, 13, false)
            end
            local ux, uy = nil, nil
            if state.player then
                ux, uy = ox + state.player[1] * k, oy - state.player[2] * k
            end
            -- from the player to the order in focus: a dashed line
            local so = orders[sel]
            if so ~= nil and so.x ~= nil and ux ~= nil then
                local tx, ty = ox + so.x * k, oy - so.y * k
                local len = math.sqrt((tx - ux) ^ 2 + (ty - uy) ^ 2)
                local dash, space = 8, 6
                local n = math.floor(len / (dash + space))
                for q = 0, n do
                    local a, b = q * (dash + space) / len, math.min(1, (q * (dash + space) + dash) / len)
                    if a < 1 then
                        line(ux + (tx - ux) * a, uy + (ty - uy) * a, ux + (tx - ux) * b, uy + (ty - uy) * b, C.focus, 2, 0.8)
                    end
                end
            end
            -- the pins: the number of the order on the list; the one in focus last, on top
            local function pin(n, o, on)
                local qx, qy = ox + o.x * k, oy - o.y * k
                if o.hot then
                    circle(qx, qy, 17, KIND.bad) -- on a gang's turf: a red rim
                elseif on then
                    circle(qx, qy, 17, C.focus, 0.35)
                end
                circle(qx, qy, 14, if on then C.focus else C.rowOn)
                text(tostring(n), qx - 14, qy - 10, if on then C.dark else C.text, 15, 3, 28, "center")
                if on then
                    -- his name and how far he is, under the pin (above it at the bottom of the map)
                    local label = if o.far then string.format("%s  -  %s", o.who, o.far) else o.who
                    local lw = width(label, face(13, 2)) + 16
                    local lx = math.clamp(qx - lw / 2, mx + 8, mx + mw - 8 - lw)
                    local ly = if qy + 22 + 24 > my + mh - 30 then qy - 22 - 24 else qy + 22
                    rect(lx, ly, lw, 24, C.panel, 8)
                    text(label, lx, ly + 4, C.text, 13, 2, lw, "center")
                end
            end
            for n, o in ipairs(orders) do
                if n ~= sel and o.x ~= nil then
                    pin(n, o, false)
                end
            end
            if ux ~= nil then
                circle(ux, uy, 11, C.you, 0.25)
                circle(ux, uy, 6, C.you)
            end
            if so ~= nil and so.x ~= nil then
                pin(sel, so, true)
            end
            rect(mx + mw - 38, my + 10, 28, 42, C.well, 8, 0.85)
            text("N", mx + mw - 34, my + 14, C.muted, 13, 2, 20, "center")
            line(mx + mw - 24, my + 34, mx + mw - 24, my + 46, C.muted, 2)
        end

        -- (1.2.2) The Orders tab: the orders on the left, the one in focus opened
        -- out with its figures and its buttons; the map on the right.
        local function orders_panel()
            local x0, fullH = px + 28, py + ph - 22 - bodyY
            -- (1.2.4) the list takes 70 % of the width, the map the rest
            local gap = 14
            local listW = math.floor((pw - 56 - gap) * 0.655) -- (1.2.5) the map a little wider
            local slotCost = orderSlots.cost
            local sel = math.clamp(state.order, 1, math.max(1, #orders + (if slotCost ~= nil then 1 else 0)))
            local dx, dw = x0 + listW + gap, pw - 56 - listW - gap
            orders_map(dx, bodyY, dw, fullH, sel)

            local shown = math.max(#orders, math.min(orderSlots.open, orderSlots.max))
            local o = orders[sel]
            -- the lines of the order in focus, two to a row
            local facts = {}
            if o ~= nil then
                local hot = o.heat or 0
                -- (1.2.5: his price, the profit and the total are on every card, see `head`)
                -- red while the player carries less than the buyer asks for
                table.insert(facts, { "You carry", string.format("%s of %s", grams(math.min(o.drug.carried, o.grams)), grams(o.grams)), if o.drug.carried < o.grams then KIND.bad else C.text })
                -- (a long gang name: "of 100" is left out, see below)
                table.insert(facts, { "Turf", if o.turf then string.format("%s  -  heat %d of 100", o.turf, hot) else "Nobody's", if hot >= 50 then KIND.bad elseif hot >= 25 then KIND.warn else C.text,
                    if o.turf then string.format("%s  -  heat %d", o.turf, hot) else nil })
                if o.police ~= nil then
                    local word = o.policeWord or "Medium"
                    table.insert(facts, { "Police", if o.policeExact then string.format("%s  -  %d%% seen", word, math.floor(o.police * 100 + 0.5)) else word,
                        if word == "High" then KIND.bad elseif word == "Medium" then KIND.warn else C.text })
                end
                if o.trap ~= nil then
                    local pct = math.floor(o.trap * 100 + 0.5)
                    table.insert(facts, { "Trap risk", if o.trapExact then string.format("%d%%", pct) elseif pct >= 25 then "High" elseif pct >= 10 then "Medium" else "Low",
                        if pct >= 25 then KIND.bad elseif pct >= 10 then KIND.warn else C.text })
                end
            end
            -- a line under the buttons only when there is something to say of this
            -- order: a dead drop, a gang's turf
            local noted = o ~= nil and (o.dropShow or o.hot ~= nil)
            local HEAD, FACT, GAP = 96, 32, 8
            local openH = if o ~= nil then HEAD + 16 + math.ceil(#facts / 2) * FACT + 14 + 44 + (if noted then 30 else 0) + 20 else 0
            local slotH = if slotCost == nil then 0 elseif o == nil then 184 else 58
            -- (1.2.6) Every card has its full height, with room around its figures;
            -- when the list is taller than the panel it scrolls with the arrows:
            -- the card in focus is always whole on the screen, and a card that
            -- would be cut is not drawn at all.
            local rowH = 96
            local rows = shown + (if slotCost ~= nil then 1 else 0)
            local selRow = if o ~= nil then sel else rows
            local function height(i)
                return if i > shown then slotH elseif i == sel and o ~= nil then openH else rowH
            end
            local function span(a, b)
                local h = 0
                for i = a, b do
                    h += height(i) + (if i > a then GAP else 0)
                end
                return h
            end
            local top = math.clamp(state.orderTop or 1, 1, math.max(1, rows))
            if selRow < top then
                top = selRow
            end
            while top < selRow and span(top, selRow) > fullH do
                top += 1
            end
            while top > 1 and span(top - 1, rows) <= fullH do
                top -= 1
            end
            state.orderTop = top
            if rows > 0 and span(1, rows) > fullH then
                -- where the list is: a thin bar between the list and the map
                local all = span(1, rows)
                local seen = math.min(fullH, span(top, rows))
                local before = if top > 1 then span(1, top - 1) + GAP else 0
                local bx = x0 + listW + (gap - 4) / 2
                rect(bx, bodyY, 4, fullH, C.track, 2, 0.5)
                rect(bx, bodyY + fullH * before / all, 4, math.max(24, fullH * seen / all), C.muted, 2)
            end

            -- (1.2.5) A card: what is asked for, then who asks, at what share of the
            -- market price and how far he is, with the tags; on the right three
            -- figures one above the other, each of its own size: his price (small),
            -- the profit (small, on a faint band that sets the lines apart), the
            -- total (large).
            local FIG_W = 250
            local function head(n, v, y, h, on)
                local rare = (v.factor or 1) >= RARE_FROM
                local cy = y + h / 2
                circle(x0 + 48, cy, 26, if on then C.card else C.panel)
                icon(v.drug.id, x0 + 48, cy, 28, C.icon)
                -- its number, as on the map
                circle(x0 + 26, cy - 20, 11, if on then C.focus else C.rowOn)
                text(tostring(n), x0 + 16, cy - 28, if on then C.dark else C.text, 12, 3, 20, "center")
                local ty = cy - 22
                text(string.format("%s of %s", grams(v.grams), v.drug.name), x0 + 92, ty - 2, C.text, 19, 3, listW - 92 - FIG_W - 44)
                local tag = v.who
                text(tag, x0 + 92, ty + 26, C.muted, 15, false)
                local tx = x0 + 92 + width(tag, face(15, false))
                -- (his share of the market price is the first figure on the right)
                if v.far then
                    local far = "  -  " .. v.far
                    text(far, tx, ty + 26, C.muted, 15, false)
                    tx += width(far, face(15, false))
                end
                for _, t in ipairs({ { v.hot, "GANG TURF", KIND.bad }, { v.drop, "DEAD DROP", C.focus }, { v.customer, "CUSTOMER", C.crew }, { v.active, "MARKED", C.focus } }) do
                    if t[1] and tx + 12 + width(t[2], face(12, 2)) < x0 + listW - FIG_W - 40 then
                        text(t[2], tx + 12, ty + 28, t[3], 12, 2)
                        tx += 12 + width(t[2], face(12, 2))
                    end
                end
                -- the three figures
                local fx = x0 + listW - 24 - FIG_W
                local profit = (v.rate - v.cost) * v.grams
                local gain = math.floor(math.abs(profit) + 0.5)
                local pitch = 22
                local fy = cy - pitch * 1.5
                text("His price", fx, fy + (pitch - 19) / 2, C.muted, 15, false)
                text(string.format("%d%% of the market price", math.floor((v.factor or 1) * 100 + 0.5)), fx, fy + (pitch - 16) / 2, if rare then KIND.warn else C.text, 13, 2, FIG_W, "right")
                fy += pitch
                rect(fx - 10, fy, FIG_W + 20, pitch, if on then C.card else C.panel, 5, if on then 0.45 else 0.6)
                text("Potential profit", fx, fy + (pitch - 19) / 2, C.muted, 15, false)
                text((if profit >= 0 then "+ " else "- ") .. money(gain), fx, fy + (pitch - 16) / 2, if profit >= 0 then C.crew else KIND.bad, 13, 2, FIG_W, "right")
                text("Order total", fx, fy + pitch + (pitch - 19) / 2, C.muted, 15, false)
                text(money(math.floor(v.rate * v.grams + 0.5)), fx, fy + pitch + (pitch - 24) / 2, C.text, 19, 3, FIG_W, "right")
            end

            local y = bodyY
            for i = 1, shown do
                local v = orders[i]
                if i < top or y + height(i) > bodyY + fullH + 0.5 then
                    if i >= top then
                        y = math.huge -- nothing fits after a card that does not
                    end
                    continue
                end
                if v == nil then
                    -- a slot that waits for an order, with its own wait
                    rect(x0, y, listW, rowH, C.card, 12, 0.55)
                    circle(x0 + 48, y + rowH / 2, 26, C.panel, 0.7)
                    local waiting = "Waiting for an order"
                    local mine = orderWaits[i - #orders]
                    if mine ~= nil and mine > 0 then
                        local left = math.ceil(mine)
                        waiting = string.format("Next order in %d:%02d", left // 60, left % 60)
                    end
                    text(waiting, x0 + 92, y + rowH / 2 - 10, C.faint, 16, true)
                    y += rowH + GAP
                elseif i ~= sel then
                    rect(x0, y, listW, rowH, C.card, 12)
                    head(i, v, y, rowH, false)
                    y += rowH + GAP
                else
                    ring(x0, y, listW, openH, 12, C.panel)
                    rect(x0, y, listW, openH, C.panel, 12)
                    head(i, v, y, HEAD, true)
                    line(x0 + 24, y + HEAD, x0 + listW - 24, y + HEAD, C.line, 1)
                    local colW = (listW - 48 - 56) / 2
                    for n, f in ipairs(facts) do
                        local fx = x0 + 24 + ((n - 1) % 2) * (colW + 56)
                        local fy = y + HEAD + 16 + ((n - 1) // 2) * FACT
                        text(f[1], fx, fy, C.muted, 16, false)
                        -- the shorter wording when the value would run into its label
                        local value = f[2]
                        if f[4] ~= nil and width(f[1], face(16, false)) + 14 + width(value, face(16, 2)) > colW then
                            value = f[4]
                        end
                        text(value, fx, fy, f[3], 16, 2, colW, "right")
                    end
                    local by = y + HEAD + 16 + math.ceil(#facts / 2) * FACT + 14
                    local onCancel = state.orderBtn == 2
                    if v.dropShow then
                        -- (Dead Drop) a third button, between the two, on a customer's order once
                        -- the perk is owned: he picks the order up at a locker now. Dim while every
                        -- locker is still of no use, with the time left ("Dead drop 2min"), and
                        -- while the stash does not hold the whole order.
                        local onDrop = state.orderBtn == 3
                        local bw = (listW - 48 - 24) / 3
                        local wait = math.ceil(v.dropWait or 0)
                        local label = if v.dropReady or wait <= 0 then "Dead drop" elseif wait >= 60 then string.format("Dead drop %dmin", math.ceil(wait / 60))
                            else string.format("Dead drop %ds", wait)
                        button(if v.active then "Remove marker" else "Mark on map", x0 + 24, by, bw, 44, not onCancel and not onDrop, true, 17, C.card)
                        button(label, x0 + 24 + bw + 12, by, bw, 44, onDrop, v.dropReady == true and v.dropCan == true, 17, C.card)
                        button("Cancel order", x0 + 24 + (bw + 12) * 2, by, bw, 44, onCancel, true, 17, C.card)
                    else
                        local bw = (listW - 48 - 12) / 2
                        button(if v.active then "Remove marker" else "Mark on map", x0 + 24, by, bw, 44, not onCancel, true, 18, C.card)
                        button("Cancel order", x0 + 24 + bw + 12, by, bw, 44, onCancel, true, 18, C.card)
                    end
                    local note = if v.dropShow and v.dropCan and v.dropReady then string.format("Dead drop: %s (75%%) at %s.", money(v.dropPrice or 0), v.dropAt or "a locker")
                        elseif v.dropShow and not v.dropReady then "Dead drop: every locker has served. Wait for one to be ready."
                        elseif v.dropShow then "Dead drop: your stash does not hold the whole order."
                        elseif v.hot then string.format("On %s turf: this deal raises your heat with them a lot.", v.hot)
                        else ""
                    if note ~= "" then
                        text(note, x0 + 24, by + 54, C.faint, 14, false, listW - 48)
                    end
                    y += openH + GAP
                end
            end
            if shown == 0 and slotCost == nil then
                rect(x0, bodyY, listW, 130, C.card, 12)
                text("No orders right now", x0 + 24, bodyY + 22, C.text, 22, false)
                for i, l in ipairs(wrap("Buyers ask for the drugs your sellers sell: unlock a seller in the Profile tab. New orders come in by themselves.", listW - 48, face(15, false))) do
                    text(l, x0 + 24, bodyY + 58 + (i - 1) * 22, C.muted, 15, false)
                end
            end
            -- the line that unlocks one more slot: a dashed outline, a plus, the price;
            -- in focus it opens out with what a slot is and its button
            if slotCost ~= nil and rows >= top and y + slotH <= bodyY + fullH + 0.5 then
                local on = o == nil
                local h = slotH
                local c = if on then C.focus else C.track
                local dash, space = 12, 9
                local n = math.floor((listW - 24 + space) / (dash + space))
                local step = (listW - 24 - dash) / math.max(1, n - 1)
                for q = 0, n - 1 do
                    line(x0 + 12 + q * step, y, x0 + 12 + q * step + dash, y, c, 2)
                    line(x0 + 12 + q * step, y + h, x0 + 12 + q * step + dash, y + h, c, 2)
                end
                for _, yy in ipairs({ y + 12, y + h - 12 - dash }) do
                    line(x0, yy, x0, yy + dash, c, 2)
                    line(x0 + listW, yy, x0 + listW, yy + dash, c, 2)
                end
                line(x0 + 38, y + 29, x0 + 58, y + 29, if on then C.text else C.muted, 2)
                line(x0 + 48, y + 19, x0 + 48, y + 39, if on then C.text else C.muted, 2)
                text("Unlock new slot", x0 + 92, y + 8, if on then C.text else C.muted, 17, 3)
                text(money(slotCost), x0 + 92, y + 32, C.faint, 14, false)
                if on then
                    local nth = orderSlots.open + 1
                    text(string.format("Slots unlocked: %d of %d", orderSlots.open, orderSlots.max), x0, y + 10, C.muted, 15, false, listW - 24, "right")
                    text("LC wallet: " .. money(walletNow), x0, y + 33, C.muted, 15, false, listW - 24, "right")
                    for i, l in ipairs(wrap("One more order on your board at a time. Paid from your LC wallet first, then from BuckMe. Each slot costs more than the one before.", listW - 48, face(14, false))) do
                        text(l, x0 + 24, y + 70 + (i - 1) * 20, C.faint, 14, false)
                    end
                    button(string.format("Unlock slot %d (%s)", nth, money(slotCost)), x0 + 24, y + h - 58, listW - 48, 44, true, true, 18)
                end
            end
        end

        -- The Debug tab: a list of things to set or do, for trying the mod out.
        local function debug_panel()
            local x0, fullH = px + 28, py + ph - 22 - bodyY
            local listW, gap = 620, 14
            local v = debugView
            local sel = math.clamp(state.debug or 1, 1, #DEBUG)
            -- the lines share the height of the panel: 40 px each while they fit
            local rowGap = 4
            local rowH = math.min(40, math.floor((fullH + rowGap) / #DEBUG) - rowGap)
            local ty = math.floor((rowH - 20) / 2)
            for i, row in ipairs(DEBUG) do
                local y = bodyY + (i - 1) * (rowH + rowGap)
                local on = i == sel
                if on then
                    ring(x0, y, listW, rowH, 10, C.panel)
                end
                rect(x0, y, listW, rowH, if on then C.panel else C.card, 10)
                local label = row.label
                if row.id == "sellers" and v.sellers then
                    label = "Lock the paid sellers again"
                end
                text(label, x0 + 18, y + ty, C.text, 16, on)
                local value = nil
                if row.id == "level" then
                    value = string.format("<  %s  >", tostring(v.level or "?"))
                elseif row.id == "slots" then
                    value = string.format("<  %s of %s  >", tostring(v.slots or "?"), tostring(v.slotsMax or "?"))
                elseif row.id == "copsnext" then
                    value = if v.copsNext then "ON" else "off"
                elseif row.id == "trapnext" then
                    value = if v.trapNext then "ON" else "off"
                end
                if value then
                    text(value, x0, y + ty, if on then C.text else C.muted, 16, 2, listW - 18, "right")
                end
            end
            local dx, dw = x0 + listW + gap, pw - 56 - listW - gap
            rect(dx, bodyY, dw, fullH, C.card, 12)
            text("Debug", dx + 28, bodyY + 22, C.text, 22, false)
            for i, l in ipairs(wrap("For trying the mod out. Up and down choose a line, Enter does it; left and right change a level or the slots.", dw - 56, face(14, false))) do
                text(l, dx + 28, bodyY + 58 + (i - 1) * 20, C.muted, 14, false)
            end
            local rows = {
                { "Level", tostring(v.level or "?") .. (if v.rank then ", " .. v.rank else "") },
                { "Earned from deals", if v.earned then money(v.earned) else "?" },
                { "LC wallet", money(walletNow) },
                { "Order slots", string.format("%s of %s", tostring(v.slots or "?"), tostring(v.slotsMax or "?")) },
                { "Sellers unlocked", tostring(v.open or "?") },
                { "You carry", if v.carried then grams(v.carried) else "?" },
                { "Wait before the next order", if (v.wait or 0) > 0 then string.format("%d s", math.ceil(v.wait)) else "none" },
                { "Version", tostring(v.version or "?") },
            }
            line(dx + 28, bodyY + 128, dx + dw - 28, bodyY + 128, C.line, 1)
            for i, r in ipairs(rows) do
                text(r[1], dx + 28, bodyY + 142 + (i - 1) * 31, C.muted, 16, false)
                text(r[2], dx, bodyY + 142 + (i - 1) * 31, C.text, 16, 2, dw - 28, "right")
            end
        end

        -- The Stash houses tab: the places to buy, like the game's app for garages.
        -- The stash is shared by all of them: each house owned adds room.
        local function houses_panel()
            local x0, fullH = px + 28, py + ph - 22 - bodyY
            local listW, gap = 520, 14
            local sel = math.clamp(state.house, 1, math.max(1, #houses))
            local rowH = 84
            local owned = 0
            for _, h in ipairs(houses) do
                if h.open then
                    owned += 1
                end
            end
            for i, h in ipairs(houses) do
                local y = bodyY + (i - 1) * (rowH + 10)
                if i == sel then
                    ring(x0, y, listW, rowH, 12, C.panel)
                end
                rect(x0, y, listW, rowH, if i == sel then C.panel else C.card, 12)
                -- a house, drawn with a few shapes
                local cx, cy = x0 + 44, y + rowH / 2
                circle(cx, cy, 26, if i == sel then C.card else C.panel)
                local ink = if h.open then C.focus else C.icon
                rect(cx - 11, cy - 3, 22, 15, ink, 2)
                line(cx - 15, cy - 2, cx, cy - 15, ink, 3.5)
                line(cx, cy - 15, cx + 15, cy - 2, ink, 3.5)
                rect(cx - 3, cy + 3, 6, 9, if i == sel then C.card else C.panel, 1)
                text(h.name, x0 + 86, y + 17, C.text, 18, 3, listW - 86 - 150)
                text(string.format("%s  -  +%s", h.area or "", grams(h.grams)), x0 + 86, y + 46, C.muted, 14, false, listW - 86 - 110)
                if h.open then
                    text("OWNED", x0, y + 19, C.crew, 14, 2, listW - 20, "right")
                else
                    text(money(h.cost), x0, y + 17, C.text, 18, 3, listW - 20, "right")
                end
                text(h.far or "", x0, y + 46, C.muted, 14, false, listW - 20, "right")
            end
            local dx, dw = x0 + listW + gap, pw - 56 - listW - gap
            rect(dx, bodyY, dw, fullH, C.card, 12)
            local h = houses[sel]
            if h == nil then
                text("No locker", dx + 28, bodyY + 28, C.text, 22, false)
                return
            end
            rect(dx + 28, bodyY + 30, 5, 30, if h.open then C.crew else C.focus, 2.5)
            text(h.name, dx + 44, bodyY + 27, C.text, 27, 2, dw - 72)
            text(h.area or "", dx + 44, bodyY + 64, C.muted, 14, false)
            local rows = {
                { "Storage", "+" .. grams(h.grams) .. " of every drug" },
                { "Price", if (h.cost or 0) == 0 then "Free" else money(h.cost) },
                { "Distance", h.far or "unknown" },
                { "Lockers owned", string.format("%d of %d", owned, #houses) },
                { "Your stash holds", grams(CAPACITY) .. " of every drug", C.focus },
            }
            for i, r in ipairs(rows) do
                if i == 4 then
                    line(dx + 28, bodyY + 106 + (i - 1) * 33 - 6, dx + dw - 28, bodyY + 106 + (i - 1) * 33 - 6, C.line, 1)
                end
                local y = bodyY + 106 + (i - 1) * 33 + (if i >= 4 then 8 else 0)
                text(r[1], dx + 28, y, C.muted, 16, false)
                text(r[2], dx, y, r[3] or C.text, 16, 2, dw - 28, "right")
            end
            local by = bodyY + fullH - 90
            local label = if h.open then "Set GPS" else string.format("Buy (%s)", money(h.cost))
            if houseMove then
                local bw = (dw - 56 - 12) / 2
                button(label, dx + 28, by, bw, 44, state.houseBtn ~= 2, true, 18)
                button("Move here (debug)", dx + 28 + bw + 12, by, bw, 44, state.houseBtn == 2, true, 18)
            else
                button(label, dx + 28, by, dw - 56, 44, true, true, 18)
            end
            text(if h.open then "The stash is shared: what you store at one house is at every other." else "Paid from your LC wallet first, then from BuckMe.", dx + 28, by + 54, C.muted, 14, false, dw - 56)
        end

        -- The Customers tab: the buyers who come back, the most hooked first; on
        -- the right, the one that has the keys.
        local function customers_panel()
            local x0, fullH = px + 28, py + ph - 22 - bodyY
            local listW, gap = 520, 14
            local dx, dw = x0 + listW + gap, pw - 56 - listW - gap
            local sel = math.clamp(state.customer or 1, 1, math.max(1, #customers))
            local rowH = math.min(84, math.floor((fullH + 8) / math.max(1, #customers)) - 8)
            local function bar(x, y, w, h, c)
                rect(x, y, w, h, C.track, h / 2)
                local fill = w * math.clamp(c.points / math.max(1, c.top or 100), 0, 1)
                if fill >= h then
                    rect(x, y, fill, h, C.focus, h / 2)
                end
            end
            for i, c in ipairs(customers) do
                local y = bodyY + (i - 1) * (rowH + 8)
                if i == sel then
                    ring(x0, y, listW, rowH, 12, C.panel)
                end
                rect(x0, y, listW, rowH, if i == sel then C.panel else C.card, 12)
                local mid = y + rowH / 2
                text(c.name, x0 + 24, mid - 24, C.text, 18, 3, listW - 220)
                text(string.format("%s  -  %d deal%s", c.level, c.deals, if c.deals == 1 then "" else "s"), x0 + 24, mid + 4, C.muted, 14, false, listW - 220)
                text(string.format("%d / %d", c.points, c.top or 100), x0, mid - 22, C.text, 14, 2, listW - 20, "right")
                bar(x0 + listW - 20 - 160, mid + 8, 160, 8, c)
            end
            rect(dx, bodyY, dw, fullH, C.card, 12)
            local c = customers[sel]
            if c == nil then
                rect(x0, bodyY, listW, 84, C.card, 12, 0.55)
                text("No customer yet", x0 + 24, bodyY + 30, C.faint, 16, true)
                text("Customers", dx + 28, bodyY + 22, C.text, 22, false)
                for i, l in ipairs(wrap("Most buyers order once. Now and then, one who got all he asked for comes back: he is listed here, and his orders come more often as he gets hooked. Deliver less than he asked for and he trusts you less.", dw - 56, face(14, false))) do
                    text(l, dx + 28, bodyY + 60 + (i - 1) * 20, C.muted, 14, false)
                end
                return
            end
            rect(dx + 28, bodyY + 30, 5, 30, C.focus, 2.5)
            text(c.name, dx + 44, bodyY + 27, C.text, 27, 2, dw - 72)
            text(c.level .. " customer", dx + 44, bodyY + 64, C.muted, 14, false)
            text(string.format("%d of %d", c.points, c.top or 100), dx, bodyY + 34, C.text, 20, 3, dw - 28, "right")
            bar(dx + 28, bodyY + 100, dw - 56, 10, c)
            -- what his level of loyalty is worth, and what the next one will be
            local function worth(pay, size)
                if (pay or 0) <= 0 and (size or 1) <= 1 then
                    return "no bonus yet"
                end
                return string.format("pays %d%% more, orders %d%% more", math.floor((pay or 0) * 100 + 0.5), math.floor(((size or 1) - 1) * 100 + 0.5))
            end
            text(string.format("%s: %s", c.level, worth(c.pay, c.size)), dx + 28, bodyY + 124, C.text, 14, false)
            text(if c.nextAt then string.format("Next: %s, at %d points: %s, and orders more often", c.nextName or "", c.nextAt, worth(c.nextPay, c.nextSize))
                else "As hooked as a customer gets", dx + 28, bodyY + 145, C.muted, 14, false)
            local fav = nil
            for _, d in ipairs(drugs) do
                if d.id == c.favourite then
                    fav = d.short or d.name
                end
            end
            local rows = {
                { "Deals", tostring(c.deals) },
                { "Bought", grams(c.grams) },
                { "Paid you", money(c.spent) },
                { "Buys most", fav or "nothing yet" },
                { "Last deal", if c.lastDrug then string.format("%s of %s", grams(c.lastGrams or 0), c.lastDrug) else "none yet" },
                { "Orders delivered short", tostring(c.short), if (c.short or 0) > 0 then KIND.bad else nil },
            }
            line(dx + 28, bodyY + 174, dx + dw - 28, bodyY + 174, C.line, 1)
            for i, r in ipairs(rows) do
                local y = bodyY + 186 + (i - 1) * 31
                text(r[1], dx + 28, y, C.muted, 16, false)
                text(r[2], dx, y, r[3] or C.text, 16, 2, dw - 28, "right")
            end
            -- The contact can be removed, by holding Enter: a destructive button,
            -- faint at rest; held, a red bar fills it from the left, and the
            -- contact is gone when it is full.
            do
                local bx, by, bw, bh = dx + 28, bodyY + fullH - 152, dw - 56, 44
                local hold = if state.customerHold ~= nil and state.customerHold.name == c.name then state.customerHold.t / Screen.holdSeconds else nil
                rect(bx, by, bw, bh, KIND.bad, bh / 2, if hold then 0.28 else 0.16)
                if hold then
                    rect(bx, by, math.max(bh, bw * math.clamp(hold, 0, 1)), bh, KIND.bad, bh / 2)
                end
                text(if hold then "Removing " .. c.name .. "..." else "Hold to remove contact", bx, by + (bh - 18 * 1.3) / 2,
                    if hold then C.text else KIND.bad, 18, 3, bw, "center")
                text(if hold then "Let go to keep him." else "He stops ordering and does not come back.", dx + 28, bodyY + fullH - 100, C.muted, 14, false)
            end
            for i, l in ipairs(wrap("A full order adds 10 points, an order delivered short takes 15 away; at 0 he is gone. Each level of loyalty makes him order more often, pay more and order more.", dw - 56, face(14, false))) do
                text(l, dx + 28, bodyY + fullH - 74 + (i - 1) * 20, C.muted, 14, false)
            end
        end

        -- The Perks tab: the perks on the left, with the ranks owned; on the right
        -- the one that has the keys, its three ranks and the button that buys the next.
        local function perks_panel()
            local x0, fullH = px + 28, py + ph - 22 - bodyY
            local listW, gap = 520, 14
            local dx, dw = x0 + listW + gap, pw - 56 - listW - gap
            local sel = math.clamp(state.perk or 1, 1, math.max(1, #perks))
            local rowH = math.min(84, math.floor((fullH + 8) / math.max(1, #perks)) - 8)
            local ROMAN = { "I", "II", "III" }
            local function pips(x, y, p)
                for i = 1, p.top do
                    rect(x + (i - 1) * 34, y, 28, 8, if i <= p.rank then C.focus else C.track, 4)
                end
            end
            for i, p in ipairs(perks) do
                local y = bodyY + (i - 1) * (rowH + 8)
                if i == sel then
                    ring(x0, y, listW, rowH, 12, C.panel)
                end
                rect(x0, y, listW, rowH, if i == sel then C.panel else C.card, 12)
                local mid = y + rowH / 2
                text(p.name, x0 + 24, mid - 24, C.text, 18, 3, listW - 220)
                text(p.kind, x0 + 24, mid + 4, C.muted, 14, false, listW - 220)
                text(if p.rank >= p.top then "Top rank" elseif p.locked then "Level " .. tostring(p.needs) else money(p.cost or 0), x0, mid - 22,
                    if p.rank >= p.top then C.crew elseif p.locked then C.faint else C.text, 14, 2, listW - 20, "right")
                pips(x0 + listW - 20 - 96, mid + 8, p)
            end
            rect(dx, bodyY, dw, fullH, C.card, 12)
            local p = perks[sel]
            if p == nil then
                return
            end
            rect(dx + 28, bodyY + 30, 5, 30, C.focus, 2.5)
            text(p.name, dx + 44, bodyY + 27, C.text, 27, 2, dw - 72)
            text(p.kind, dx + 44, bodyY + 64, C.muted, 14, false)
            text(string.format("Rank %d of %d", p.rank, p.top), dx, bodyY + 34, C.text, 20, 3, dw - 28, "right")
            local ty = bodyY + 100
            for _, l in ipairs(wrap(p.text, dw - 56, face(15, false))) do
                text(l, dx + 28, ty, C.muted, 15, false)
                ty += 21
            end
            ty += 12
            line(dx + 28, ty, dx + dw - 28, ty, C.line, 1)
            ty += 16
            -- the three ranks: owned, the next one, the ones after
            for i, r in ipairs(p.ranks) do
                local nextOne = i == p.rank + 1
                rect(dx + 28, ty, dw - 56, 56, C.panel, 10, if r.owned or nextOne then 1 else 0.5)
                text(ROMAN[i] or tostring(i), dx + 44, ty + 16, if r.owned then C.focus elseif nextOne then C.text else C.faint, 18, 3)
                text(r.text, dx + 86, ty + 9, if r.owned or nextOne then C.text else C.faint, 15, 2, dw - 56 - 86 - 16)
                text(if r.owned then "Owned" else string.format("%s  -  from level %d", money(r.cost), r.level), dx + 86, ty + 31,
                    if r.owned then C.crew else C.muted, 13, false)
                ty += 64
            end
            local by = bodyY + fullH - 72
            -- (Dead Drop) whether the pickups are on, and how many lockers are ready
            if p.note ~= nil then
                text(p.note, dx + 28, by - 30, C.text, 14, false, dw - 56)
            end
            if p.rank >= p.top then
                button("Every rank owned", dx + 28, by, dw - 56, 44, true, false, 18)
            elseif p.locked then
                button(string.format("Opens at level %d", p.needs), dx + 28, by, dw - 56, 44, true, false, 18)
            else
                button(string.format("Buy rank %s for %s", ROMAN[p.rank + 1] or "", money(p.cost)), dx + 28, by, dw - 56, 44, true, true, 18)
            end
        end

        if state.shop ~= nil then
            quiet = false
            shop_list()
        elseif state.tab == 8 then
            perks_panel()
        elseif state.tab == 7 then
            customers_panel()
        elseif state.tab == 6 then
            houses_panel()
        elseif state.tab == 5 then
            debug_panel()
        elseif state.tab == 4 then
            orders_panel()
        elseif state.tab == 3 then
            profile_panel()
        elseif state.tab == 2 then
            drugs_panel()
        else
            gangs_panel()
        end


        -- Dialog: a modal over the panel, focus starts on Cancel
        local dialog = state.dialog
        if dialog then
            local w, h = 520, 214
            local x, y = (W - w) / 2, (H - h) / 2
            rect(px, py, pw, ph, C.scrim, 18, 0.6)
            rect(x - 1, y - 1, w + 2, h + 2, C.line, 17)
            rect(x, y, w, h, C.card, 16)
            text(dialog.title, x + 28, y + 24, C.text, 23, true, w - 56)
            for i, l in ipairs(wrap(dialog.body, w - 56, face(16, false))) do
                if i <= 3 then
                    text(l, x + 28, y + 64 + (i - 1) * 23, C.muted, 16)
                end
            end
            local bw, bh, by = 150, 40, y + h - 62
            local cancelX, confirmX = x + w - 28 - bw * 2 - 14, x + w - 28 - bw
            button("Cancel", cancelX, by, bw, bh, dialog.index == 1, true, 16)
            button(dialog.confirm, confirmX, by, bw, bh, dialog.index ~= 1, true, 16)
        end
        toast()
    end

    return Screen
end
