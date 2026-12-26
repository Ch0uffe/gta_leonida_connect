-- Leonida Connect 1.3.0 (`scripts/leonida_connect.luau`)
--
-- A drug-dealing mod for GTA VI story mode, for VISE. One menu (F3):
--   Profile    the dealer's level (twenty of them, earned from deals; drugs and
--              sellers come with the levels), the LC wallet, the lockers.
--   Stash      what the player carries and what his stash holds; which drugs
--              he sells. Deposits and withdrawals at a locker.
--   Orders     buyers who each want some of a drug at their own price. The
--              player marks the ones he goes for and hands over on the spot.
--   Customers  the buyers who come back, and how hooked each one is.
--   Perks      upgrades in three ranks, paid with the money of the deals.
-- Around the deals: the police may see one, a customer the player lost comes
-- back for revenge, and a deal on a gang's turf raises the heat there until
-- some deals are traps (lc_trouble).
--
-- This file holds the keys, the game calls and what ties the parts together.
--   lib/lc_ui.luau         the screen (drawing, keys of the menu)
--   lib/lc_data.luau       drugs, sellers, lockers, gangs and their places
--   lib/lc_profile.luau    level, earnings, what is unlocked
--   lib/lc_orders.luau     the board of orders
--   lib/lc_buyer.luau      the buyer of a deal: marker, ped, hand-over
--   lib/lc_seller.luau     the sellers: markers, peds, shops
--   lib/lc_houses.luau     the lockers: markers, props, prompts
--   lib/lc_customers.luau  the customers
--   lib/lc_trouble.luau    police, revenge, gang heat, ambushes
--   lib/lc_perks.luau      the perks: what is owned, what a rank is worth
--   lib/lc_goods.luau      the game's cash and the helper plugin (drug-inv.asi)
--   lib/lc_drops.luau      packages on the ground
--   lib/lc_spots.luau      where people are (spots for buyers)
--   lib/lc_roads_1, _2     the roads of the land (the map of the Orders tab)
--   lib/lc_controls.luau   the game's controls while the menu is open
--   lib/lc_base.luau, lib/lc_keeper.luau   the Gang section (off, see GANGS)
--   LCFonts                Montserrat (SIL Open Font License)

local VERSION = "1.3.0"
-- The Debug tab of the menu, for trying the mod out: set the level, fill the
-- wallet... Put false here to take the tab out (before giving the mod away).
local DEBUG = false
-- The Gang tab: capturing a gang's place as a base, with its keeper and stash.
-- Out of the menu since 0.33 (it played little part in the mod); everything it
-- needs is still here. Put true to bring it back.
local GANGS = false
-- The Lockers tab, with "Move here (debug)" to place a locker. Since 0.43 the
-- lockers are lines of the Profile tab; the tab is kept, off, for placing new ones.
local LOCKERS_TAB = false
local CAPTURE_RANGE = 150 -- metres from a place to capture it
local HOLD_EVERY = 20 -- seconds between two checks of the base
local KEEPER_RANGE = 80 -- metres from the base where the keeper can be put
local KEY = "F3"

local function log(text)
    vise.log("LC: " .. tostring(text))
end

local Data = require("lc_data")
local Screen = require("lc_ui")(Data)
local Base = require("lc_base")(vise, log)
local Keeper = require("lc_keeper")(vise, log)
local Controls = require("lc_controls")(vise, log)
local Goods = require("lc_goods")(vise, log)
local Drops = require("lc_drops")(vise, log)
local Buyer = require("lc_buyer")(vise, log, Data)
local Profile = require("lc_profile")(vise, log)
local Seller = require("lc_seller")(vise, log, Data)
local Houses = require("lc_houses")(vise, log, Buyer.joaat)
local Orders = require("lc_orders")(log)
-- The customers: the buyers who come back. Their orders come more often the
-- more hooked they are; a new buyer never has the name of one of them.
local Customers = require("lc_customers")(vise, log)
Orders.regular = Customers.pick
-- (1.0.2) A turf order: its buyer waits on the turf of a gang whose place is
-- close to the player, between the ground the buyers keep clear of and the
-- edge of the turf.
local hot_spot -- (defined further down, once the player's position is known)
local HOT_RING = { 260, 600 } -- metres from the gang's place to the buyer
Orders.hot = function()
    return hot_spot()
end
Orders.known = function(name)
    return Customers.is(name) ~= nil
end
local function show_customers()
    Screen.set_customers(Customers.view())
end
-- Trouble: the police may see a deal with a one-time buyer; a customer the
-- player lost comes back with armed friends.
local Trouble = require("lc_trouble")(vise, log)
-- (1.0.3) The perks: what the money buys, in three ranks. What each one does
-- is where it is used: the price (Smooth Talker), the waits (Word of Mouth),
-- how far the buyers wait (Close to Home, set on lc_orders),
-- the police and the heat (Police Radar, Street Diplomacy, set on lc_trouble),
-- death (Hidden Pockets), the orders and the traps (Sixth Sense).
local Perks = require("lc_perks")(vise, log)
local function price_bonus()
    return Profile.bonus() + Perks.value("talker")
end
local function apply_perks()
    Trouble.policeScale = if Perks.rank("radar") >= 3 then Perks.unseen else 1
    Trouble.heatScale = Perks.value("diplomacy")
    Orders.farScale = Perks.value("home")
    Buyer.set_bonus(price_bonus())
end
-- (Debug) the police see the next deal for certain, whoever the buyer is
local copsNext = false
-- (Debug) the next deal is a trap for certain
local trapNext = false
Trouble.setup(Data.places, Data.gangs)
Trouble.set_police(Data.police)
Buyer.set_bonus(price_bonus())
Screen.set_profile(Profile.view())

-- VISE's own helpers: menu keys with repeat (keyboard and controller), and the
-- waypoint. The mod still opens without them.
local okInput, Input = pcall(require, "ui_kit_input")
if not okInput then
    log("ui_kit_input missing, keyboard only. " .. tostring(Input))
    Input = nil
end
local okNav, Nav = pcall(require, "world_nav")
if not okNav then
    log("world_nav missing, no GPS. " .. tostring(Nav))
    Nav = nil
end

local function natives()
    return vise.native ~= nil and vise.native.available ~= nil and vise.native.available() == true
end

-- The game's side of the menu keys (controller buttons the game reads, and
-- gameplay controls switched off while the menu is open), once natives exist.
local Game = nil
local gameTried = false
local function hook_game()
    if gameTried or Input == nil or not natives() then
        return
    end
    gameTried = true
    local ok, g = pcall(require, "ui_kit_game")
    if ok and type(g) == "table" and g.install then
        local done, err = pcall(g.install, {
            busy = function()
                return Screen.state.open
            end,
            hooks = {},
        })
        if done then
            Game = g
        else
            log("game controls not hooked. " .. tostring(err))
        end
    else
        log("ui_kit_game missing. " .. tostring(g))
    end
end

local function down(key)
    local ok, v = pcall(vise.input.is_down, key)
    return ok and v == true
end

-- True once per press of a key.
local was = {}
local function hit(key)
    local d = down(key)
    local first = d and not was[key]
    was[key] = d
    return first
end

-- The base ---------------------------------------------------------------

local base = Base.load() -- { name, compound? } or nil
local holdIn = 3

local function place_named(name)
    for _, p in ipairs(Data.places) do
        if p.name == name then
            return p
        end
    end
    return nil
end
if base ~= nil and place_named(base.name) == nil then
    log("saved base unknown, ignored / " .. base.name)
    base = nil
end
Screen.set_base(if base then base.name else nil, "unknown")
local stash = Base.load_stash() -- { [drug id] = quantity }
Screen.set_stash(stash)
Screen.state.gang, Screen.state.zone = 1, "gangs"

local function player()
    if Nav == nil then
        return nil
    end
    local ok, valid, x, y, z = pcall(Nav.player_coords)
    if ok and valid == true then
        return x, y, z
    end
    return nil
end

local function far(d)
    return if d < 950 then string.format("%d m", math.floor(d / 10 + 0.5) * 10) else string.format("%.1f km", d / 1000)
end

local lastLink = nil
-- The hideout of a place, with one log line each time the answer changes.
local function hideout_at(place, x, y, z)
    local compound, how = Base.compound_at(place.x, place.y, place.z, x, y, z)
    local line = string.format("hideout / %s / %s / %s", place.name, if compound then Base.hex(compound) else "none", tostring(how))
    if line ~= lastLink then
        lastLink = line
        log(line)
    end
    return compound, how
end

-- Checks the base and keeps its gang away. Returns its status.
local function hold_base()
    if base == nil then
        return "unknown"
    end
    if base.compound == nil then
        -- A base captured without a hideout looks for one whenever the player is there.
        local place = place_named(base.name)
        local x, y, z = player()
        if place and x and math.sqrt((place.x - x) ^ 2 + (place.y - y) ^ 2) <= CAPTURE_RANGE then
            local compound = hideout_at(place, x, y, z)
            if compound ~= nil and Base.cleared(compound) == true then
                base.compound = compound
                Base.save(base)
                log(string.format("base linked / %s / %s", base.name, Base.hex(compound)))
            end
        end
        if base.compound == nil then
            return "unlinked"
        end
    end
    local cleared = Base.cleared(base.compound)
    if cleared == true then
        return if Base.hold(base.compound) then "secure" else "unknown"
    elseif cleared == false then
        return "occupied"
    end
    return "unknown"
end

-- What the menu offers for a place, and why not when it cannot be captured.
local function inspect(place)
    if place.gang == "Independent" then
        return nil
    end
    if base ~= nil and base.name == place.name then
        local x, y = player()
        local d = if x then math.sqrt((place.x - x) ^ 2 + (place.y - y) ^ 2) else nil
        return { kind = "abandon", enabled = true, keeper = d ~= nil and d <= KEEPER_RANGE,
            keeper_note = if d == nil then "Your position is unknown" elseif d > KEEPER_RANGE then "Stand in your base first, " .. far(d) .. " away" else "He will stand where you are, facing your way" }
    end
    if not natives() then
        return { kind = "capture", enabled = false, note = "The game is not ready" }
    end
    local x, y, z = player()
    if x == nil then
        return { kind = "capture", enabled = false, note = "Your position is unknown" }
    end
    local d = math.sqrt((place.x - x) ^ 2 + (place.y - y) ^ 2)
    if d > CAPTURE_RANGE then
        return { kind = "capture", enabled = false, note = "Go there first, " .. far(d) .. " away" }
    end
    local compound, why = hideout_at(place, x, y, z)
    if compound == nil then
        return { kind = "capture", enabled = true, note = "No game hideout found here", why = why }
    end
    local cleared = Base.cleared(compound)
    if cleared == nil then
        return { kind = "capture", enabled = false, note = "The hideout cannot be read" }
    elseif cleared == false then
        return { kind = "capture", enabled = false, note = "Clear the gang out first" }
    end
    return { kind = "capture", enabled = true, compound = compound }
end
Screen.inspect = function(place)
    local ok, info = pcall(inspect, place)
    if not ok then
        log("inspect failed / " .. place.name .. " / " .. tostring(info))
        return nil
    end
    return info
end

local function abandon()
    if base == nil then
        return
    end
    local old = base
    if old.compound ~= nil then
        local ok = Base.release(old.compound)
        log(string.format("base released / %s / %s / %s", old.name, Base.hex(old.compound), if ok then "ok" else "failed"))
    else
        log("base released / " .. old.name .. " / no hideout")
    end
    base = nil
    Base.save(nil)
end

local function capture(place)
    local info = inspect(place)
    if info == nil or info.kind ~= "capture" or not info.enabled then
        Screen.toast(if info and info.note then info.note else "This place cannot be captured", "warn")
        return
    end
    abandon()
    base = { name = place.name, compound = info.compound }
    local saved = Base.save(base)
    local status = hold_base()
    holdIn = HOLD_EVERY
    Screen.set_base(base.name, status)
    Screen.toast(place.name .. " is your base", "good", "Base captured")
    log(string.format("base captured / %s / %s / %s / saved %s%s", place.name,
        if info.compound then Base.hex(info.compound) else "no hideout", status, tostring(saved),
        if info.why then " / " .. info.why else ""))
end

local unblock = 0 -- seconds the gameplay controls stay off after closing

-- True while a key or button the menu uses is still held. The game's controls
-- stay off until they are all let go: a key that closed the menu and is still
-- down would otherwise reach the game (Backspace throwing a punch).
local MENU_KEYS = { "BACKSPACE", "BACK", "ENTER", "RETURN", "UP", "DOWN", "LEFT", "RIGHT", "Q", "E", "SPACE", "HOME", "END" }
local MENU_BUTTONS = { "A", "B", "X", "Y", "LB", "RB", "DPAD_UP", "DPAD_DOWN", "DPAD_LEFT", "DPAD_RIGHT" }
local function menu_key_held()
    for _, k in ipairs(MENU_KEYS) do
        if down(k) then
            return true
        end
    end
    if vise.input.pad_is_down ~= nil then
        for _, b in ipairs(MENU_BUTTONS) do
            local ok, v = pcall(vise.input.pad_is_down, b)
            if ok and v == true then
                return true
            end
        end
    end
    return false
end
local playerIn = 0
local failed = false

-- VODKA turns keyboard keys into controller buttons (its bindings.ini: Q is
-- also RB, E is also D-pad right). One press of Q would so read as "tab left"
-- from the key and, a moment later, as "tab right" from RB. The tab keys are
-- therefore read here: Q and E from the keyboard, LB and RB from the pad only
-- when no such key was down just before.
local sinceQ, sinceE = 10, 10
local MIRROR = 0.8 -- seconds a pad button may trail the key it mirrors

local function pad_hit(button)
    local ok, v = false, false
    if vise.input.pad_is_down ~= nil then
        ok, v = pcall(vise.input.pad_is_down, button)
    end
    local d = ok and v == true
    local first = d and not was["pad:" .. button]
    was["pad:" .. button] = d
    return first
end

-- The controller's way to open and close the menu: PAD_OPEN held together,
-- once per press. Not while Q or E is down on the keyboard: VODKA reads those
-- keys as controller buttons too (see MIRROR), and they are not the controller.
local PAD_OPEN = { "RB", "DPAD_DOWN" }
local padOpenWas = false
local function pad_combo()
    local all = vise.input.pad_is_down ~= nil and not down("Q") and not down("E")
    if all then
        for _, b in ipairs(PAD_OPEN) do
            local ok, v = pcall(vise.input.pad_is_down, b)
            if not (ok and v == true) then
                all = false
            end
        end
    end
    local first = all and not padOpenWas
    padOpenWas = all
    if first and Input ~= nil then
        Input.set_device("pad") -- the hints name the controller's buttons from the start
    end
    return first
end
local function read_keys(dt)
    local p = {}
    sinceQ = if down("Q") then 0 else sinceQ + dt
    sinceE = if down("E") then 0 else sinceE + dt
    if Input ~= nil then
        Input.poll(dt)
        p.up, p.down = Input.pressed("up"), Input.pressed("down")
        p.left, p.right = Input.pressed("left"), Input.pressed("right")
        p.accept, p.back = Input.pressed("accept"), Input.pressed("back")
        p.alt = Input.pressed("alt")
    else
        p.up, p.down, p.left, p.right = hit("UP"), hit("DOWN"), hit("LEFT"), hit("RIGHT")
        p.alt = hit("SPACE")
    end
    local arrow = hit("RIGHT")
    if sinceE < MIRROR then
        p.right = arrow -- E mirrors D-pad right: only the real arrow key counts
    end
    local lb, rb = pad_hit("LB"), pad_hit("RB")
    p.tab_left = hit("Q") or (lb and sinceQ > MIRROR and sinceE > MIRROR)
    p.tab_right = hit("E") or (rb and sinceQ > MIRROR and sinceE > MIRROR)
    -- the same keys under the names other VISE mods use
    p.accept = hit("ENTER") or p.accept
    -- held down, for what asks for a long press (removing a contact)
    p.accept_held = down("ENTER") or (Input ~= nil and Input.held("accept") == true)
    p.back = hit("BACKSPACE") or p.back
    p.home, p.last = hit("HOME"), hit("END")
    return p
end

local keeperIn = 0
local dropsIn, dropX, dropY, dropZ = 0, nil, nil, nil
local marketIn = 0
local buyerHere = false
local withKeeper = false -- the menu was opened by the keeper: deposits allowed

-- What the player carries: the mod's own bag ({ [drug id] = grams }), kept
-- with the stash in VODKA\scripts\.data. It is apart from the game's
-- inventory on purpose: the drugs of the game (a brick taken in a hideout) are
-- the game's, sold to its fences, and are not counted here; the drugs of the
-- mod are sold to the mod's buyers only.
local bag = {}
do
    local ok, v = pcall(function()
        return vise.storage.get("bag")
    end)
    if ok and type(v) == "table" then
        for _, d in ipairs(Data.drugs) do
            local n = v[d.id]
            if type(n) == "number" and n >= 1 then
                bag[d.id] = math.floor(n)
            end
        end
    end
end

local function bag_total()
    local n = 0
    for _, g in pairs(bag) do
        n += g
    end
    return n
end
Screen.set_carried(bag)
-- (0.10 to 0.12 showed a duffel in the hand while the bag held something. It
-- was removed in 0.18.0; the request below puts away one a reload left behind.)
vise.log("drug_dealer: PROP D 7")

local function bag_add(drug, grams)
    bag[drug.id] = math.max(0, (bag[drug.id] or 0) + grams)
    if bag[drug.id] == 0 then
        bag[drug.id] = nil
    end
    pcall(function()
        vise.storage.set("bag", bag)
    end)
    Screen.set_carried(bag)
end

-- Dying costs everything carried: the bag is emptied (the stash is safe).
local deadIn, wasDead = 0, false
local function death_watch(dt)
    deadIn -= dt
    if deadIn > 0 then
        return
    end
    deadIn = 0.5
    local okP, ped = pcall(vise.native.call, "PLAYER::PLAYER_PED_ID", "->h")
    if not okP or type(ped) ~= "string" then
        return
    end
    local ok, dead = pcall(vise.native.call, "ENTITY::IS_ENTITY_DEAD", "h->b", ped)
    dead = ok and dead == true
    if dead and not wasDead then
        local lost = bag_total()
        if lost > 0 then
            -- (Hidden Pockets: a share of each drug carried is kept, rounded down)
            local keep, kept = Perks.value("pockets"), 0
            for id, n in pairs(bag) do
                local left = math.floor(n * keep)
                bag[id] = if left > 0 then left else nil
                kept += left
            end
            lost -= kept
            pcall(function()
                vise.storage.set("bag", bag)
            end)
            Screen.set_carried(bag)
            Screen.toast(if kept > 0 then string.format("You died: %dg are lost, your hidden pockets kept %dg", lost, kept)
                else string.format("You died: the %dg you carried are lost", lost), "bad", "Bag lost")
        end
        log(string.format("player died / %d g lost", lost))
        Trouble.player_died()
    end
    wasDead = dead
end

-- From the bag into the stash, `room` grams at most. Returns the grams moved.
local function store(drug, room)
    local n = math.min(bag[drug.id] or 0, math.max(0, room))
    if n < 1 then
        return 0
    end
    bag_add(drug, -n)
    stash[drug.id] = (stash[drug.id] or 0) + n
    Base.save_stash(stash)
    Screen.set_stash(stash)
    log(string.format("stored / %s / %d / stash %d", drug.name, n, stash[drug.id]))
    return n
end

local function paid(arrived, dollars)
    log(string.format("paid / $%d / %s", dollars, if arrived then "seen in the pockets" else "not seen in the pockets after 4 s"))
    if not arrived then
        Screen.toast("The cash was not seen to arrive. Is the helper plugin drug-inv.asi active?", "warn")
    end
end

-- The LC wallet: every deal is paid into it. It is the mod's own number,
-- kept with the rest; it pays for unlocks and can be sent to BuckMe from the
-- Profile tab.
local purse = 0
do
    local ok, v = pcall(function()
        return vise.storage.get("wallet")
    end)
    if ok and type(v) == "number" and v > 0 then
        purse = math.floor(v)
    end
end
local function purse_add(dollars)
    purse = math.max(0, purse + dollars)
    pcall(function()
        vise.storage.set("wallet", purse)
    end)
    Screen.set_wallet(purse, Goods.banking())
end
Screen.set_wallet(purse, false)

-- A level was reached: it is the player's, with what it opens.
local after_level -- (set further down: the sellers and the drugs a level opens)
local function level_up(level)
    Buyer.set_bonus(price_bonus())
    Screen.set_profile(Profile.view())
    local l = Profile.levels[level]
    Screen.toast(string.format("Level %d: %s. Buyers pay %d%% more, and bigger, better orders come in more often.", level, l.name, math.floor(l.bonus * 100 + 0.5)), "good", "Level up")
    if after_level ~= nil then
        after_level(level)
    end
end

-- What the Profile tab lists to unlock: the sellers.
local function seller_open(id)
    for _, seller in ipairs(Data.sellers or {}) do
        if seller.id == id then
            -- (1.0.3) a seller opens with the player's level; one paid for with an
            -- older version stays open
            -- (a seller that has a `cost` in the data is still one to pay for)
            if seller.cost ~= nil then
                return seller.cost == 0 or Profile.has_seller(id)
            end
            return Profile.level() >= (seller.level or 1) or Profile.has_seller(id)
        end
    end
    return false
end
local function show_unlocks()
    local list = {}
    for _, seller in ipairs(Data.sellers or {}) do
        local names, stock = {}, {}
        for _, id in ipairs(seller.stock) do
            stock[id] = true
            for _, d in ipairs(Screen.drugs) do
                if d.id == id then
                    table.insert(names, d.short or d.name)
                end
            end
        end
        table.insert(list, { id = seller.id, name = seller.name, level = seller.level or 1, cost = seller.cost,
            open = seller_open(seller.id), sells = if #names == #Screen.drugs then "everything" else table.concat(names, ", "), stock = stock,
            x = seller.x, y = seller.y, z = seller.z or 0 })
    end
    Screen.set_unlocks(list)
end
show_unlocks()
-- (1.0.3) what a level opens: a seller, a drug. Said once, when it is reached.
after_level = function(level)
    show_unlocks()
    for _, seller in ipairs(Data.sellers or {}) do
        if (seller.level or 1) == level then
            Screen.toast(string.format("%s sells to you from now on. He is on your map.", seller.name), "good", "Seller unlocked")
            log(string.format("seller open / %s / level %d", seller.name, level))
        end
    end
    local names = {}
    for _, d in ipairs(Data.drugs or {}) do
        if (d.unlock or 1) == level then
            table.insert(names, d.short or d.name)
        end
    end
    if #names > 0 then
        Screen.toast(string.format("%s: you can buy, store and sell it now.", table.concat(names, " and ")), "good", "Drug unlocked")
    end
end


local function unlock_seller(id)
    for _, seller in ipairs(Data.sellers or {}) do
        if seller.id == id then
            Profile.unlock_seller(id)
            show_unlocks()
            Screen.toast(string.format("%s is on your map. He sells to you from now on.", seller.name), "good", "Seller unlocked")
        end
    end
end

-- Something is unlocked (a level, a seller): paid with the money kept on the
-- profile first, the rest out of the BuckMe account. Never with the cash in
-- the pockets. `what` says what, for when BuckMe has paid.
local house_bought -- (defined further down)
-- The stash houses. The stash is one inventory, reached at any house the
-- player owns; each house adds to what the stash holds of every drug.
-- `houseSpots`: where the player moved a house (Debug), kept with the rest.
local houseSpots = {}
do
    local ok, v = pcall(function()
        return vise.storage.get("house_spots")
    end)
    if ok and type(v) == "table" then
        for id, p in pairs(v) do
            if type(id) == "string" and type(p) == "table" and type(p.x) == "number" and type(p.y) == "number" then
                houseSpots[id] = { x = p.x, y = p.y, z = if type(p.z) == "number" then p.z else 0, heading = if type(p.heading) == "number" then p.heading else nil, ground = p.ground == true or nil }
            end
        end
    end
end
local function house_open(h)
    return Profile.has_house(h.id) or (h.cost or 0) == 0
end
local function house_spot(h)
    local p = houseSpots[h.id]
    if p ~= nil then
        return p.x, p.y, p.z, true, p.heading or 0, p.ground == true
    end
    return h.x, h.y, h.z or 0, h.exact == true, h.heading or 0, h.ground == true
end
local function show_houses()
    local owned, list, room = {}, {}, 0
    local px, py = player()
    for _, h in ipairs(Data.houses or {}) do
        local x, y, z, exact, heading, ground = house_spot(h)
        local open = house_open(h)
        if open then
            room += h.grams
            table.insert(owned, { id = h.id, name = h.name, x = x, y = y, z = z, exact = exact, heading = heading, ground = ground })
        end
        table.insert(list, { id = h.id, name = h.name, area = h.area, cost = h.cost or 0, grams = h.grams, open = open, x = x, y = y, z = z,
            far = if px then far(math.sqrt((x - px) ^ 2 + (y - py) ^ 2)) else nil })
    end
    Houses.set(owned)
    if #list > 0 then
        Screen.set_capacity(room)
    end
    Screen.set_houses(list, room, DEBUG and LOCKERS_TAB, LOCKERS_TAB)
end

local function spend(cost, name, what)
    if purse >= cost then
        purse_add(-cost)
        return true
    elseif Goods.paying() then
        Screen.toast("One moment: a payment is still going through", "warn")
    else
        what.purse, what.name, what.cost = purse, name, cost
        if not Goods.bank_pay(cost - purse, what) then
            Screen.toast("BuckMe could not be reached: the helper plugin drug-inv.asi is needed", "warn")
        end
    end
    return false
end

-- The Perks tab. A rank is paid like the other unlocks: the LC wallet, then BuckMe.
-- (1.0.7) Dead Drop: the customers pick their orders up at the lockers, when
-- the player sends them (a button of the Orders tab). Each locker the player
-- owns serves one pickup, then is of no use for a while (`lockerWait`,
-- seconds, by locker; the perk's rank says how long).
local lockerWait = {}
local function lockers_ready()
    local ready, owned = 0, 0
    for _, h in ipairs(Data.houses or {}) do
        if house_open(h) then
            owned += 1
            if (lockerWait[h.id] or 0) <= 0 then
                ready += 1
            end
        end
    end
    return ready, owned
end
local function show_perks()
    local list = Perks.view(Profile.level())
    for _, p in ipairs(list) do
        if p.id == "drop" and p.rank >= 1 then
            local ready, owned = lockers_ready()
            p.note = string.format("%d of %d lockers ready for a pickup. Send a customer from the Orders tab.", ready, owned)
        end
    end
    Screen.set_perks(list)
end
local function perk_bought(id)
    apply_perks()
    show_perks()
    for _, p in ipairs(Perks.view(Profile.level())) do
        if p.id == id then
            Screen.toast(string.format("%s, rank %d of %d: %s.", p.name, p.rank, p.top, p.ranks[p.rank].text), "good", "Perk bought")
        end
    end
end
local function buy_perk(id)
    local nxt = Perks.next(id)
    local name = id
    for _, p in ipairs(Perks.list) do
        if p.id == id then
            name = p.name
        end
    end
    if nxt == nil then
        Screen.toast(string.format("%s is at its top rank", name), "info", "Perks")
    elseif Profile.level() < nxt.level then
        Screen.toast(string.format("Rank %d of %s opens at level %d. You are level %d.", nxt.rank, name, nxt.level, Profile.level()), "warn", "Locked")
    elseif spend(nxt.cost, string.format("%s, rank %d", name, nxt.rank), { perk = id }) then
        Perks.buy(id)
        perk_bought(id)
    end
end
show_perks()
apply_perks()

local function buy_seller(id)
    for _, seller in ipairs(Data.sellers or {}) do
        if seller.id == id and not seller_open(id) then
            if spend(seller.cost, seller.name, { seller = id }) then
                unlock_seller(id)
            end
        end
    end
end

local function banked(done, dollars)
    if done then
        purse_add(-dollars)
        Screen.toast(Screen.money(dollars) .. " sent to your BuckMe account", "cash", "Transfer")
        log(string.format("transfer / $%d / moved to BuckMe", dollars))
    else
        Screen.set_wallet(purse, false)
        Screen.toast("BuckMe did not take the money. It stays in your LC wallet.", "warn", "Transfer")
        log(string.format("transfer failed / $%d / the plugin did not confirm the deposit", dollars))
    end
end

-- The Orders tab. The player puts a marker on the orders he goes for; the
-- nearest marked one is the deal that lc_buyer runs.
-- Each empty slot waits for its own order (0.44): `slotWaits` holds one count
-- of seconds per empty slot. A slot emptied by a sale waits two minutes, by a
-- cancelled order one, by an order that ran out half a minute or so; two slots
-- never count down together (at least 20 s apart).
local slotWaits = {}
local WAIT_SOLD, WAIT_CALLED_OFF = 120, 60
local WAIT_APART = 20
local function wait_add(base)
    local v = math.max(0, base) * Perks.value("word") -- (Word of Mouth: orders come sooner)
    local moved = true
    while moved do
        moved = false
        for _, t in ipairs(slotWaits) do
            if math.abs(v - t) < WAIT_APART then
                v = math.max(v, t) + WAIT_APART + math.random() * 25
                moved = true
            end
        end
    end
    table.insert(slotWaits, v)
    table.sort(slotWaits)
end
-- the longest of the waits (0: no slot is waiting)
local function wait_longest()
    local n = 0
    for _, t in ipairs(slotWaits) do
        n = math.max(n, t)
    end
    return n
end
-- every slot that waits is ready now
local function wait_clear()
    for i in ipairs(slotWaits) do
        slotWaits[i] = 0
    end
end

-- What a gram of a drug costs at the cheapest seller who has it.
-- What a seller asks for a gram of a drug: his share of its price (some sellers
-- are cheaper than others for some drugs).
local function seller_price(seller, drug)
    local share = (seller.shares and seller.shares[drug.id]) or seller.buy or 0.5
    return math.floor(drug.price * share + 0.5)
end

-- (The cheapest among the sellers the player has unlocked; among all of them if none of his has it.)
local function cost_of(drug)
    local best, any = nil, nil
    for _, s in ipairs(Data.sellers or {}) do
        if table.find(s.stock, drug.id) then
            local p = seller_price(s, drug)
            any = if any then math.min(any, p) else p
            if seller_open(s.id) then
                best = if best then math.min(best, p) else p
            end
        end
    end
    return best or any or math.floor(drug.price * 0.5 + 0.5)
end

-- whose turf an order's buyer waits on, and the player's heat with that gang
local function turf_name(x, y)
    local gang = Trouble.turf(x, y)
    return if gang then gang.name else nil
end
local function turf_heat(x, y)
    local gang = Trouble.turf(x, y)
    return if gang then Trouble.heat(gang.id) else nil
end

-- Dead Drop: can this order go to a locker (the perk, a customer's order, all of
-- it in the stash); the locker that would serve it (the nearest one that is
-- ready) and, failing one, how long until the first is; what the customer pays.
local function drop_can(o)
    return Perks.rank("drop") >= 1 and o.customer == true and (stash[o.drug.id] or 0) >= o.grams
end
local function drop_locker(o)
    local locker, best, soonest = nil, math.huge, nil
    for _, h in ipairs(Data.houses or {}) do
        if house_open(h) then
            local wait = lockerWait[h.id] or 0
            if wait <= 0 then
                local x, y = house_spot(h)
                local d = (x - o.x) ^ 2 + (y - o.y) ^ 2
                if d < best then
                    locker, best = h, d
                end
            elseif soonest == nil or wait < soonest then
                soonest = wait
            end
        end
    end
    return locker, soonest
end
local function drop_price(o)
    return math.floor(math.floor(Buyer.price(o.drug, 1) * o.factor + 0.5) * o.grams * Perks.dropShare + 0.5)
end
local function order_view(o, x, y, active)
    -- (Dead Drop) the button shows on a customer's order once the perk is owned
    local dropShow = Perks.rank("drop") >= 1 and o.customer == true
    local dropCan = drop_can(o)
    local dropLocker, dropWait = nil, nil
    if dropShow then
        dropLocker, dropWait = drop_locker(o)
    end
    local market = Buyer.price(o.drug, 1)
    return {
        id = o.id, who = o.who, drug = o.drug, grams = o.grams, x = o.x, y = o.y, active = active, size = o.kind, factor = o.factor, customer = o.customer == true,
        turf = turf_name(o.x, o.y), heat = turf_heat(o.x, o.y), hot = o.hot,
        -- (Police Radar: how watched the buyer's spot is; a deal with a customer is never seen)
        police = if Perks.rank("radar") >= 1 and o.customer ~= true then Trouble.police_chance(Profile.level(), o.x, o.y) else nil,
        policeWord = if Perks.rank("radar") >= 1 and o.customer ~= true then select(2, Trouble.watch(o.x, o.y)) else nil, policeExact = Perks.rank("radar") >= 2,
        -- (Sixth Sense: how likely this order is a trap; a customer's never is)
        -- (Dead Drop: this order can go to a locker now)
        drop = dropCan and dropLocker ~= nil,
        dropShow = dropShow, dropCan = dropCan, dropReady = dropLocker ~= nil, dropWait = dropWait, dropAt = if dropLocker then dropLocker.name else nil,
        dropPrice = if dropCan then drop_price(o) else nil,
        trap = if Perks.rank("sense") >= 1 and o.customer ~= true then (Trouble.trap_chance(o.x, o.y)) else nil, trapExact = Perks.rank("sense") >= 2,
        market = market, rate = math.floor(market * o.factor + 0.5), cost = cost_of(o.drug),
        dist = if x then math.sqrt((o.x - x) ^ 2 + (o.y - y) ^ 2) else nil,
        far = if x then far(math.sqrt((o.x - x) ^ 2 + (o.y - y) ^ 2)) else nil,
    }
end

local function show_orders()
    local x, y = player()
    local list = {}
    for _, o in ipairs(Orders.list) do
        table.insert(list, order_view(o, x, y, o.marked == true))
    end
    -- the accepted order first, then the nearest buyer first
    table.sort(list, function(a, b)
        if a.active ~= b.active then
            return a.active == true
        elseif a.dist ~= nil and b.dist ~= nil and a.dist ~= b.dist then
            return a.dist < b.dist
        end
        return a.id < b.id
    end)
    local open = Profile.slots()
    Screen.set_orders(list, slotWaits, { open = open, max = Orders.max, cost = Orders.cost(open + 1) })
end

-- One more order slot: one more line on the board. Paid like the other unlocks.
local function unlock_slot()
    local n = Profile.unlock_slot()
    show_orders()
    Screen.toast(string.format("Your board now holds %d orders at a time.", n), "good", "Order slot unlocked")
end

local function buy_slot()
    local n = Profile.slots() + 1
    local cost = Orders.cost(n)
    if cost == nil then
        Screen.toast("Every order slot is unlocked", "warn", "Order slots")
    elseif spend(cost, "Order slot " .. n, { slot = true }) then
        unlock_slot()
    end
end

-- An order of the board, by its number.
local function order_of(id)
    for _, o in ipairs(Orders.list) do
        if o.id == id then
            return o
        end
    end
    return nil
end

-- The deal under way is dropped if it is for this order.
local function drop_deal(id)
    local deal = Buyer.deal()
    if deal ~= nil and deal.order == id then
        Buyer.cancel()
    end
end

local dealIn = 0 -- seconds before the deal under way is looked at again
-- A marker is put on an order (or taken off): its buyer is on the map, and he
-- is there when the player arrives. Any number of orders can be marked.
local function mark_order(id)
    local order = order_of(id)
    local x, _, z = player()
    if order == nil or x == nil then
        Screen.toast("That order is gone", "warn")
        return
    end
    if order.marked then
        order.marked = nil
        Buyer.unpin(id)
        drop_deal(id)
        Screen.toast(string.format("No marker on %s any more", order.who), "info", "Marker removed")
        return
    end
    order.marked = true
    Buyer.pin(id, order.x, order.y, z)
    dealIn = 0 -- the deal under way is looked at again at once
    local gps = false
    if Nav ~= nil then
        local ok, set = pcall(Nav.set_waypoint, order.x, order.y, z, 0)
        gps = ok and set == true
    end
    Screen.toast(string.format("%s waits for %dg of %s%s", order.who, order.grams, order.drug.name, if gps then ". GPS set." else ""), "good", "Marker placed")
    log(string.format("order marked / %s / %dg of %s", order.who, order.grams, order.drug.name))
end

-- An order is turned down: it leaves the board, and the next one takes a while.
local function cancel_order(id)
    local order = order_of(id)
    if order == nil then
        return
    end
    Buyer.unpin(id)
    drop_deal(id)
    Orders.take(id)
    wait_add(WAIT_CALLED_OFF)
    Screen.toast(string.format("%s's order is cancelled", order.who), "info", "Order cancelled")
    log(string.format("order cancelled / %s / %dg of %s", order.who, order.grams, order.drug.name))
end

-- Which marked order is the deal under way: the nearest one. Its buyer is the
-- one who appears when the player arrives. Looked at now and then.
local function pick_deal(dt, x, y, z)
    dealIn -= dt
    if dealIn > 0 or x == nil then
        return
    end
    dealIn = 1
    local nearest, best = nil, math.huge
    for _, o in ipairs(Orders.list) do
        if o.marked then
            local d = (o.x - x) ^ 2 + (o.y - y) ^ 2
            if d < best then
                nearest, best = o, d
            end
        end
    end
    local deal = Buyer.deal()
    if deal ~= nil and deal.order ~= nil and (order_of(deal.order) == nil or not order_of(deal.order).marked) then
        Buyer.cancel() -- its order is gone
        deal = nil
    end
    if nearest == nil or (deal ~= nil and deal.order == nearest.id) then
        return
    end
    if deal ~= nil then
        -- another marked buyer is clearly nearer, and this one is not standing there yet
        local now = math.sqrt((deal.x - x) ^ 2 + (deal.y - y) ^ 2)
        if Buyer.present() or math.sqrt(best) + 60 > now then
            return
        end
        Buyer.cancel()
    end
    local view = order_view(nearest, x, y, true)
    Buyer.open(nearest.drug, nearest.grams, math.floor(view.rate * nearest.grams + 0.5), nearest.x, nearest.y, z, { order = nearest.id, who = nearest.who, hot = nearest.hot, pinned = true })
end

-- The buyer's prompt was pressed: what he ordered leaves the bag and he pays.
local function sell()
    local deal = Buyer.deal()
    if deal == nil or Goods.paying() then
        return
    end
    local have = bag[deal.drug.id] or 0
    if have < 1 then
        Screen.toast("You carry no " .. deal.drug.name, "warn")
        return
    end
    local qty = math.min(deal.qty, have)
    local price = math.floor(deal.rate * qty + 0.5)
    -- every deal is paid into the LC wallet; from there it is sent to BuckMe
    purse_add(price)
    bag_add(deal.drug, -qty)
    -- the hand-over is played by both: the player gives, the buyer takes
    local okPed, me = pcall(vise.native.call, "PLAYER::PLAYER_PED_ID", "->h")
    Buyer.hand_over(if okPed then me else nil)
    Buyer.finish()
    if deal.order ~= nil then
        Buyer.unpin(deal.order)
        Orders.take(deal.order)
    end
    wait_add(WAIT_SOLD)
    local reached = Profile.sold(deal.drug, qty, price) -- a new level, if this sale earned it
    Screen.set_profile(Profile.view())
    Screen.toast(string.format("Sold %dg of %s. %s added to your LC wallet.", qty, deal.drug.name, Screen.money(price)), "cash", "Deal done")
    log(string.format("sold / %s / %d / $%d", deal.drug.name, qty, price))
    -- the buyer: a customer gains or loses points, somebody new may come back
    if deal.who ~= nil then
        local known = Customers.is(deal.who)
        local before = if known then select(2, Customers.level(known.points)) else nil
        local what, c = Customers.deal(deal.who, deal.drug, qty, deal.qty, price)
        if what == "new" then
            Screen.toast(string.format("%s liked the deal and will order again. See the Customers tab.", deal.who), "good", "New customer")
        elseif what == "left" then
            -- he does not let it go: he will be back, armed and not alone
            Trouble.revenge(deal.who)
            Screen.toast(string.format("You were short again: %s stopped buying from you. Watch your back.", deal.who), "bad", "Customer lost")
        elseif what == "down" and c ~= nil then
            Screen.toast(string.format("You were short of what %s asked for: he trusts you less (%d of %d).", deal.who, c.points, Customers.top), "warn", "Customer")
        elseif what == "up" and c ~= nil then
            local now = select(2, Customers.level(c.points))
            if now ~= before then
                Screen.toast(string.format("%s is now %s: his orders come more often.", deal.who, now), "good", "Customer")
            end
        end
        if what ~= nil then
            show_customers()
        end
        -- a buyer who came once: the deal was done in the open, the police may have seen it
        if copsNext or (known == nil and what == nil) then
            local stars, patrols = Trouble.seen(qty, copsNext, Profile.level(), deal.x, deal.y)
            if copsNext then
                copsNext = false
                log("debug / the police saw this deal for certain / " .. tostring(stars) .. " stars")
            end
            if stars ~= nil then
                -- patrols are sent to where the deal was: how many depends on the dealer's level
                local px, py, pz = player()
                local n = Trouble.patrols(px, py, pz, patrols)
                Screen.toast(string.format("The police saw the deal: you are wanted, %d star%s%s.", stars, if stars == 1 then "" else "s",
                    if n > 0 then ", and " .. n * Trouble.perPatrol .. " officers are close" else ""), "bad", "Police")
            end
        end
    end
    -- a deal on a gang's turf: the player's heat with that gang goes up
    -- (a turf order raises it a lot more, and the player is told every time)
    local gang, heatBefore, heatNow = Trouble.dealt(deal.x, deal.y, qty, deal.hot ~= nil)
    if gang ~= nil and deal.hot ~= nil then
        Screen.toast(string.format("You dealt on %s turf and they know it. Heat %d of 100: the hotter, the more of your deals there are traps.", gang.name, heatNow),
            if heatNow >= 50 then "bad" else "warn", "Gang heat")
    elseif gang ~= nil and heatNow // 25 > heatBefore // 25 then
        Screen.toast(string.format("%s %s. Heat %d of 100: the hotter, the more of your deals there are traps.", gang.name,
            if heatNow >= 75 then "want you dead" elseif heatNow >= 50 then "are looking for you" else "noticed you dealing on their turf", heatNow), "warn", "Gang heat")
    end
    if reached ~= nil then
        level_up(reached)
    end
end

local function nothing() end

-- A purchase at a seller: the cash was seen to leave the pockets, or was not.
-- Drugs bought at a seller go into the bag. `from`: what paid.
local function bought(what, dollars, from)
    bag_add(what.drug, what.grams)
    Screen.toast(string.format("Bought %dg of %s for %s, paid from %s", what.grams, what.drug.name, Screen.money(dollars), from), "cash", "Purchase")
    log(string.format("bought / %s / %d / $%d / %s", what.drug.name, what.grams, dollars, from))
end

-- A stash house was paid for.
function house_bought(id)
    for _, h in ipairs(Data.houses or {}) do
        if h.id == id then
            Profile.buy_house(id)
            show_houses()
            Screen.toast(string.format("%s is yours: %dg more of every drug in the stash.", h.name, h.grams), "good", "Locker bought")
        end
    end
end
local function buy_house(id)
    for _, h in ipairs(Data.houses or {}) do
        if h.id == id and not house_open(h) then
            if spend(h.cost, h.name, { house = id }) then
                house_bought(id)
            end
        end
    end
end
-- (Debug) A house is put where the player stands; the spot is written to the log.
-- A locker put there by hand (a mod menu's object spawner): the nearest
-- prop_am_locker_02b within 15 m of the player, with where it stands and the
-- way it is turned.
local LOCKER_MODEL = "0xbe5c4e13d5df45fe"
local function placed_locker(x, y, z)
    local ok, o = pcall(vise.native.call, "OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,b,b,b->h", x, y, z, 15.0, LOCKER_MODEL, false, false, false)
    if not ok or type(o) ~= "string" or #o ~= 16 or o == string.rep("\0", 16) then
        return nil
    end
    local okC, ox, oy, oz = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", o, true)
    local okH, oh = pcall(vise.native.call, "ENTITY::GET_ENTITY_HEADING", "h->f32", o)
    if okC and type(ox) == "number" and type(oy) == "number" and type(oz) == "number" and ox == ox and not (ox == 0 and oy == 0) then
        return ox, oy, oz, if okH and type(oh) == "number" and oh == oh then oh else 0
    end
    return nil
end

local function move_house(id)
    local x, y, z = player()
    local heading, found = 0, false
    if x ~= nil then
        -- A locker already standing here is taken as it is. Without one, the
        -- locker goes one metre in front of the player and faces him: stand
        -- where it should be used from, looking at the wall it goes against.
        local lx, ly, lz, lh = placed_locker(x, y, z or 0)
        local mx, my = Houses.locker(id)
        if lx ~= nil and mx ~= nil and math.sqrt((lx - mx) ^ 2 + (ly - my) ^ 2) < 0.5 then
            -- the nearest one is the mod's own: nothing to take
            Screen.toast("The nearest locker is the mod's own. Stand right next to the one you placed, then try again.", "warn", "Debug")
            log("stash house moved / " .. tostring(id) .. " / not moved: the nearest locker is the mod's own")
            return
        end
        if lx ~= nil then
            x, y, z, heading, found = lx, ly, lz, lh, true
        else
            local okP, ped = pcall(vise.native.call, "PLAYER::PLAYER_PED_ID", "->h")
            if okP and ped ~= nil then
                local okH, h = pcall(vise.native.call, "ENTITY::GET_ENTITY_HEADING", "h->f32", ped)
                if okH and type(h) == "number" and h == h then
                    local a = math.rad(h)
                    x, y = x - math.sin(a) * 1.0, y + math.cos(a) * 1.0
                    heading = (h + 180) % 360
                end
            end
        end
    end
    for _, h in ipairs(Data.houses or {}) do
        if h.id == id and x ~= nil then
            -- `ground`: z is the locker's own foot, not the player's height
            houseSpots[id] = { x = x, y = y, z = z or 0, heading = heading, ground = found or nil }
            pcall(function()
                vise.storage.set("house_spots", houseSpots)
            end)
            show_houses()
            Screen.toast(string.format(if found then "%s takes the locker standing here, at X %.2f, Y %.2f" else "No locker found within 15 m: %s is now one metre in front of you, at X %.2f, Y %.2f", h.name, x, y), "info", "Debug")
            log(string.format("stash house moved / %s / x=%.2f,y=%.2f,z=%.2f,heading=%.1f / %s", h.id, x, y, z or 0, heading, if found then "the locker placed here" else "in front of the player"))
        end
    end
end

local function charged(done, dollars, what)
    -- `what.purse`: BuckMe was asked for what the LC wallet did not cover
    if what.purse ~= nil then
        if done then
            purse_add(-math.min(purse, what.purse))
            if what.slot then
                unlock_slot()
            elseif what.seller then
                unlock_seller(what.seller)
            elseif what.house then
                house_bought(what.house)
            elseif what.perk then
                Perks.buy(what.perk)
                perk_bought(what.perk)
            else
                bought(what, what.cost, if what.purse > 0 then "your LC wallet and BuckMe" else "BuckMe")
            end
        elseif what.refused then
            Screen.toast(string.format("%s costs %s. Your LC wallet holds %s and BuckMe does not hold the other %s.", what.name, Screen.money(what.cost), Screen.money(what.purse), Screen.money(dollars)), "warn", "Not enough money")
        else
            Screen.toast("BuckMe did not answer. Is the helper plugin drug-inv.asi active?", "warn")
        end
        return
    end
    if done then
        bought(what, dollars, "your pockets")
    else
        Screen.toast("The payment did not go through. Is the helper plugin drug-inv.asi active?", "warn")
        log(string.format("purchase failed / %s / $%d / the cash did not leave the pockets", what.drug.name, dollars))
    end
end

-- What a seller offers: his drugs, at his share of their price.
local function shop_items(seller)
    local items = {}
    for _, id in ipairs(seller.stock) do
        for _, d in ipairs(Screen.drugs) do
            if d.id == id then
                table.insert(items, { drug = d, price = seller_price(seller, d) })
            end
        end
    end
    table.sort(items, function(a, b)
        return table.find(Screen.drugs, a.drug) < table.find(Screen.drugs, b.drug)
    end)
    return items
end

-- What the Debug tab shows.
local function show_debug()
    local view = Profile.view()
    local open, carried, all = 0, 0, true
    for _, seller in ipairs(Data.sellers or {}) do
        if seller_open(seller.id) then
            open += 1
        else
            all = false
        end
    end
    for _, n in pairs(bag) do
        carried += n
    end
    Screen.set_debug(true, { level = view.level, rank = view.name, earned = view.earned, slots = Profile.slots(), slotsMax = Orders.max,
        open = string.format("%d of %d", open, #(Data.sellers or {})), sellers = all, carried = carried, wait = wait_longest(), version = VERSION, copsNext = copsNext, trapNext = trapNext })
end
if DEBUG then
    show_debug()
end
Screen.set_gangs(GANGS)
show_houses()
show_customers()

-- A line of the Debug tab was used.
local function debug_do(id, step)
    if id == "level" then
        local level = Profile.debug_level(Profile.level() + (step or 1))
        Buyer.set_bonus(price_bonus())
        Screen.set_profile(Profile.view())
        show_unlocks()
        Screen.toast(string.format("Level %d, %s", level, Profile.levels[level].name), "info", "Debug")
    elseif id == "perks" then
        -- every perk at its top rank; asked again, none
        local all = true
        for _, p in ipairs(Perks.list) do
            all = all and Perks.rank(p.id) >= #p.ranks
        end
        for _, p in ipairs(Perks.list) do
            Perks.set(p.id, if all then 0 else #p.ranks)
        end
        apply_perks()
        show_perks()
        Screen.toast(if all then "No perk owned" else "Every perk is at rank III", "info", "Debug")
    elseif id == "slots" then
        Profile.debug_slots(Profile.slots() + (step or 1))
        show_orders()
    elseif id == "add1k" or id == "add10k" or id == "add100k" then
        local n = if id == "add1k" then 1000 elseif id == "add10k" then 10000 else 100000
        purse_add(n)
        Screen.toast(Screen.money(n) .. " added to your LC wallet", "cash", "Debug")
    elseif id == "empty" then
        purse_add(-purse)
        Screen.toast("The LC wallet is empty", "info", "Debug")
    elseif id == "sellers" then
        local all, ids = true, {}
        for _, seller in ipairs(Data.sellers or {}) do
            all = all and seller_open(seller.id)
            table.insert(ids, seller.id)
        end
        Profile.debug_sellers(if all then {} else ids)
        show_unlocks()
        Screen.toast(if all then "The paid sellers are locked again" else "Every seller is unlocked", "info", "Debug")
    elseif id == "lockers" then
        -- every locker owned, to place them; asked again, the paid ones are locked
        local all, ids = true, {}
        for _, h in ipairs(Data.houses or {}) do
            all = all and house_open(h)
            table.insert(ids, h.id)
        end
        Profile.debug_houses(if all then {} else ids)
        show_houses()
        Screen.toast(if all then "The paid lockers are locked again" else "Every locker is yours", "info", "Debug")
    elseif id == "give" then
        local n = 0
        for _, d in ipairs(Screen.drugs) do
            if not Screen.is_locked(d) then
                bag_add(d, 50)
                n += 1
            end
        end
        Screen.toast(string.format("50g of %d drugs on you", n), "info", "Debug")
    elseif id == "drop" then
        for _, d in ipairs(Screen.drugs) do
            bag_add(d, -(bag[d.id] or 0))
        end
        Screen.toast("You carry nothing", "info", "Debug")
    elseif id == "orders" then
        for i = #Orders.list, 1, -1 do
            Buyer.unpin(Orders.list[i].id)
            table.remove(Orders.list, i)
        end
        Buyer.cancel()
        table.clear(slotWaits)
        for _ = 1, Profile.slots() do
            table.insert(slotWaits, 0)
        end
        show_orders()
        Screen.toast("The board is cleared: new orders are coming in", "info", "Debug")
    elseif id == "wait" then
        wait_clear()
        show_orders()
        Screen.toast("No wait before the next order", "info", "Debug")
    elseif id == "coords" then
        -- VISE has no clipboard: the spot is written to vise.log, exact, and
        -- kept (the last 20) under "coords" in the mod's saved data.
        local x, y, z = player()
        if x == nil then
            Screen.toast("No position yet", "warn", "Debug")
        else
            local heading = 0
            local okP, ped = pcall(vise.native.call, "PLAYER::PLAYER_PED_ID", "->h")
            if okP and ped ~= nil then
                local okH, h = pcall(vise.native.call, "ENTITY::GET_ENTITY_HEADING", "h->f32", ped)
                heading = if okH and type(h) == "number" and h == h then h else 0
            end
            local line = string.format("x=%.2f,y=%.2f,z=%.2f,heading=%.1f", x, y, z or 0, heading)
            log("coordinates / " .. line)
            pcall(function()
                local kept = vise.storage.get("coords")
                kept = if type(kept) == "table" then kept else {}
                table.insert(kept, line)
                while #kept > 20 do
                    table.remove(kept, 1)
                end
                vise.storage.set("coords", kept)
            end)
            Screen.toast(string.format("X %.2f, Y %.2f, Z %.2f, heading %.0f: saved to vise.log", x, y, z or 0, heading), "info", "Coordinates")
        end
    elseif id == "customer" then
        -- somebody who orders again, at once: a name no customer has, half way up
        local name = nil
        for _, n in ipairs({ "Marcus", "Tasha", "Rico", "Jade", "Omar", "Kayla", "Benny", "Nia" }) do
            if name == nil and Customers.is(n) == nil then
                name = n
            end
        end
        if name ~= nil and Customers.add(name, 50) then
            show_customers()
            Screen.toast(name .. " is a customer, at 50 points", "info", "Debug")
        else
            Screen.toast("The list of customers is full", "warn", "Debug")
        end
    elseif id == "cops" then
        -- what a deal seen brings at the player's level
        local stars, patrols = Trouble.seen(0, true, Profile.level())
        local px, py, pz = player()
        local n = Trouble.patrols(px, py, pz, if stars then patrols else Trouble.police_tier(Profile.level()).patrols)
        Screen.toast(string.format("%s, %d officers sent", if stars then stars .. " stars" else "Wanted already, or the game refused", n * Trouble.perPatrol), "info", "Debug")
    elseif id == "copsnext" then
        copsNext = not copsNext
        Screen.toast(if copsNext then "The police will see your next deal for certain" else "Your next deal is left to chance again", "info", "Debug")
    elseif id == "trapnext" then
        trapNext = not trapNext
        Screen.toast(if trapNext then "Your next deal is a trap for certain" else "Your next deal is left to chance again", "info", "Debug")
    elseif id == "revenge" then
        Trouble.revenge("Marcus", 0)
        Screen.toast("Marcus is on his way with a crew. Close the menu.", "info", "Debug")
    elseif id == "reset" then
        Trouble.reset()
        Customers.reset()
        show_customers()
        Profile.debug_reset()
        Perks.reset()
        table.clear(lockerWait)
        apply_perks()
        show_perks()
        -- the stash is emptied (what is carried and the LC wallet are left alone)
        for id in pairs(stash) do
            stash[id] = nil
        end
        Base.save_stash(stash)
        Screen.set_stash(stash)
        -- the board: the orders were for the level and the sellers there were
        for i = #Orders.list, 1, -1 do
            Buyer.unpin(Orders.list[i].id)
            table.remove(Orders.list, i)
        end
        Buyer.cancel()
        table.clear(slotWaits)
        for _ = 1, Profile.slots() do
            table.insert(slotWaits, 0)
        end
        Screen.set_profile(Profile.view())
        show_unlocks()
        show_houses() -- the paid lockers are gone from the map, and their room with them
        show_orders()
        Screen.toast("Level 1, one order slot, the first seller and the free locker only, no perk, empty stash, no customer", "info", "Profile reset")
        log(string.format("debug reset / level %d / slots %d / stash emptied / board cleared", Profile.level(), Profile.slots()))
    end
    log("debug / " .. tostring(id) .. (if step then " / " .. tostring(step) else ""))
    show_debug()
end

local fontMisses = nil -- how many fonts VISE refused, as last written to the log
-- The drugs the player does not want orders for: { [drug id] = false }, kept with the rest.
local notSold = {}
do
    local ok, v = pcall(function()
        return vise.storage.get("selling")
    end)
    if ok and type(v) == "table" then
        for id, yes in pairs(v) do
            if type(id) == "string" and yes == false then
                notSold[id] = false
            end
        end
    end
    Screen.set_selling(notSold)
end
hot_spot = function()
    if dropX == nil then
        return nil
    end
    local place, gang = Trouble.near_place(dropX, dropY)
    if place == nil or gang == nil then
        return nil
    end
    local x, y = Buyer.spot(place.x, place.y, HOT_RING[1], HOT_RING[2])
    -- the spot is that gang's turf, and no other gang's place is nearer
    if x == nil or Trouble.turf(x, y) ~= gang then
        return nil
    end
    return x, y, gang.name
end
-- Dead Drop: a customer whose whole order is in the stash picks it up at the
-- nearest locker that is ready, for a share of its price, when the player
-- sends him there (the button of the Orders tab). Nothing happens by itself.
local function drop_now(o, locker)
    local price = drop_price(o)
    Buyer.unpin(o.id)
    drop_deal(o.id)
    stash[o.drug.id] = stash[o.drug.id] - o.grams
    Base.save_stash(stash)
    Screen.set_stash(stash)
    purse_add(price)
    local reached = Profile.sold(o.drug, o.grams, price)
    Customers.pickup(o.who, o.drug, o.grams, price)
    Orders.take(o.id)
    wait_add(WAIT_SOLD)
    lockerWait[locker.id] = Perks.value("drop")
    Screen.set_profile(Profile.view())
    show_customers()
    show_orders()
    show_perks()
    Screen.toast(string.format("%s picked up %dg of %s at %s. %s added to your LC wallet.", o.who, o.grams, o.drug.name, locker.name, Screen.money(price)),
        "cash", "Dead drop")
    log(string.format("dead drop / %s / %dg of %s / $%d / %s / next in %d s", o.who, o.grams, o.drug.name, price, locker.name, lockerWait[locker.id]))
    if reached ~= nil then
        level_up(reached)
    end
end
-- the button of the Orders tab
local function drop_order(id)
    local o = order_of(id)
    if o == nil or Perks.rank("drop") < 1 or o.customer ~= true then
        Screen.toast("That order cannot go to a locker", "warn", "Dead drop")
        return
    elseif not drop_can(o) then
        Screen.toast(string.format("Your stash holds %dg of %s: %s wants %dg. Store the rest first.", stash[o.drug.id] or 0, o.drug.name, o.who, o.grams), "warn", "Dead drop")
        return
    end
    local locker = drop_locker(o)
    if locker == nil then
        Screen.toast("Your lockers have all served a pickup. One of them has to be ready again first.", "warn", "Dead drop")
        return
    end
    drop_now(o, locker)
end
-- where an order's buyer waits: a spot that far from the player
local function order_spot(from, to)
    return Buyer.spot(dropX, dropY, from, to)
end
local ORDERS_EVERY, ordersDt = 0.25, 0
local function step(dt)
    for id, t in pairs(lockerWait) do
        lockerWait[id] = if t - dt > 0 then t - dt else nil
    end
    for i, t in ipairs(slotWaits) do
        slotWaits[i] = math.max(0, t - dt)
    end
    -- The keeper of the base: he appears near the player, his prompt opens the stash.
    if natives() then
        keeperIn -= dt
        if keeperIn <= 0 then
            keeperIn = 0.5
            local x, y = player()
            -- (the keeper belongs to the Gang tab: without it the stash houses hold the stash)
            Keeper.update(if base and GANGS then place_named(base.name) else nil, x, y, if base then base.keeper else nil)
        end
        Goods.tick(dt, nothing, nothing, nothing, paid, charged, banked)
        death_watch(dt)
        -- Drugs on the ground: the prompt of one was pressed
        dropsIn -= dt
        if dropsIn <= 0 then
            dropsIn = 0.5
            dropX, dropY, dropZ = player()
        end
        -- The buyer: he appears when the player reaches the spot
        if Buyer.tick(dt, dropX, dropY, dropZ) then
            sell()
        end
        -- The sellers: the prompt of one opens his shop
        -- The stash houses: the prompt of one opens the stash, with deposits and withdrawals
        if Houses.tick(dt, dropX, dropY, dropZ) ~= nil and not Screen.state.open then
            withKeeper = true
            Screen.open_stash()
            log("stash opened at a stash house")
            playerIn = 0
            if Input ~= nil then
                pcall(Input.settle)
            end
        end
        -- a lost customer who is due comes back with his crew
        local trouble, who, friends, heatNow = Trouble.tick(dt, dropX, dropY, dropZ, Screen.state.open)
        if trouble == "attack" then
            Screen.toast(string.format("%s is back with %d armed friend%s. He wants you dead.", who, friends, if friends == 1 then "" else "s"), "skull", "Revenge")
        elseif trouble == "cleared" then
            -- (1.1.1) a gang's ambush is over: every one of them is dead. `friends`: the heat went down
            Screen.toast(if friends then string.format("You wiped them out and %s back off. Heat down to %d of 100.", who, heatNow)
                else string.format("You wiped them out and %s want payback. Heat up to %d of 100.", who, heatNow), if friends then "good" else "bad", "Ambush over")
            show_orders()
        elseif trouble == "caught" then
            Screen.toast(string.format("%s caught up with you: %d of them are still on you. Running will not shake them.", who, friends), "skull", "Hunted")
        end
        local seller = Seller.tick(dt, dropX, dropY, dropZ, seller_open)
        if seller ~= nil and not Screen.state.open then
            withKeeper = false
            Screen.set_cash(Goods.cash())
            Screen.open_shop(seller, shop_items(seller))
            log("shop opened / " .. seller.name)
            playerIn = 0
            if Input ~= nil then
                pcall(Input.settle)
            end
            for _, k in ipairs({ "ENTER", "BACKSPACE", "HOME", "END", "UP", "DOWN", "LEFT", "RIGHT", "Q", "E" }) do
                was[k] = down(k)
            end
        end
        -- The orders: the board fills by itself with what the level lets the player
        -- sell. Looked at four times a second (1.0.0: it was every frame, with two
        -- tables and a function made each time).
        ordersDt += dt
        if dropX ~= nil and ordersDt >= ORDERS_EVERY then
            local dt = ordersDt
            ordersDt = 0
            -- Buyers only ask for what the player can lay hands on: a drug that a
            -- seller he has unlocked sells (or that he already holds).
            -- Among those, he says which he sells (Stash tab): a buyer drawn for
            -- another one does not come.
            local open, wanted = {}, {}
            for _, d in ipairs(Screen.drugs) do
                if not Screen.is_locked(d) then
                    table.insert(open, d)
                    wanted[d.id] = notSold[d.id] ~= false
                end
            end
            -- one wait per empty slot: a slot whose wait is over can take an order
            local empty = math.max(0, Profile.slots() - #Orders.list)
            while #slotWaits > empty do
                table.remove(slotWaits) -- the longest goes first (a slot was filled by other means)
            end
            while #slotWaits < empty do
                -- a slot nobody counted: the first one of a new board is ready at
                -- once, an order that ran out leaves its slot waiting a while
                wait_add(if #Orders.list == 0 and #slotWaits == 0 then 0 else 20 + math.random() * 40)
            end
            local ready = 0
            for _, t in ipairs(slotWaits) do
                if t <= 0 then
                    ready += 1
                end
            end
            local before = #Orders.list
            Orders.tick(dt, open, Profile.level(), order_spot, before + ready, wanted)
            for _ = 1, math.max(0, #Orders.list - before) do
                table.remove(slotWaits, 1) -- the slot that was ready has its order
            end
            pick_deal(dt, dropX, dropY, dropZ)
        elseif dropX == nil then
            ordersDt = 0
        end
        if Buyer.present() ~= buyerHere then
            buyerHere = Buyer.present()
            local deal = Buyer.deal()
            if buyerHere and deal ~= nil then
                -- A deal with a one-time buyer may be a trap: seldom anywhere, more
                -- often on the turf of a gang the player has heat with. Never with a
                -- customer.
                local chance, gang = Trouble.trap_chance(deal.x, deal.y)
                local trap = trapNext or (deal.who ~= nil and Customers.is(deal.who) == nil and math.random() < chance)
                -- (Sixth Sense III: half of the traps are smelled in time; the order is gone all the same)
                local dodged = trap and not trapNext and Perks.rank("sense") >= 3 and math.random() < Perks.dodge
                local n = if trap and not dodged then Trouble.ambush(gang, deal.x, deal.y, deal.z or dropZ) else 0
                if dodged then
                    if deal.order ~= nil then
                        Buyer.unpin(deal.order)
                        Orders.take(deal.order)
                    end
                    Buyer.cancel()
                    buyerHere = false
                    wait_add(WAIT_CALLED_OFF)
                    show_orders()
                    Screen.toast(if gang then string.format("Something was off: %s were waiting for you. You walked away in time.", gang.name)
                        else "Something was off: it was a trap. You walked away in time.", "warn", "Sixth Sense")
                    log(string.format("ambush dodged / %s / chance %.2f", if gang then gang.name else "robbers", chance))
                elseif n > 0 then
                    trapNext = false
                    -- there is no buyer: his order is gone, and its slot waits like after a cancelled order
                    if deal.order ~= nil then
                        Buyer.unpin(deal.order)
                        Orders.take(deal.order)
                    end
                    Buyer.cancel()
                    buyerHere = false
                    wait_add(WAIT_CALLED_OFF)
                    show_orders()
                    Screen.toast(if gang then string.format("It is a trap! %s want you off their turf: %d of them on both sides. They will not let you run.", gang.name, n)
                        else string.format("It is a trap! There is no buyer: %d armed men are here to rob you.", n), "skull", "Ambush")
                    log(string.format("ambush / %s / %d / chance %.2f", if gang then gang.name else "robbers", n, chance))
                else
                    Screen.toast("Your buyer is here", "good", "Buyer")
                end
            end
        end
        local picked = Drops.tick(dt, dropX, dropY)
        if picked ~= nil then
            Drops.take(picked)
            bag_add(picked.drug, 1)
            Screen.toast("Picked up 1g of " .. picked.drug.name, "good", "Picked up")
            log("picked up / " .. picked.drug.name)
        end
        if Keeper.tick(dt) and not Screen.state.open then
            withKeeper = true
            Screen.open_stash()
            log("stash opened by the keeper")
            playerIn = 0
            if Input ~= nil then
                pcall(Input.settle)
            end
            for _, k in ipairs({ "ENTER", "BACKSPACE", "HOME", "END", "UP", "DOWN", "LEFT", "RIGHT", "Q", "E" }) do
                was[k] = down(k)
            end
        end
    end

    -- The base is looked after whether the menu is open or not.
    holdIn -= dt
    if holdIn <= 0 then
        holdIn = HOLD_EVERY
        if base ~= nil and natives() and not GANGS then
            -- (0.50.2) The Gang section is off, so nothing shows a base any more:
            -- a base kept from before is given back, and its gang returns as the
            -- game decides. Holding it on would keep its hideout empty for good.
            local name = base.name
            abandon()
            Screen.set_base(nil, "unknown")
            log("base given back, the Gang section is off / " .. name)
        elseif base ~= nil and natives() then
            local was_status = select(2, Screen.base())
            local status = hold_base()
            Screen.set_base(base.name, status)
            if status ~= was_status then
                log(string.format("base / %s / %s", base.name, status))
            end
        end
    end

    -- (1.1.1) the controller: its buttons also open and close the menu, and the
    -- hints on the screen follow whichever was used last
    Screen.set_device(if Input ~= nil and Input.device() ~= "keyboard" then "pad" else "keyboard")
    if hit(KEY) or pad_combo() then
        withKeeper = false
        local open = Screen.toggle()
        log(if open then "menu opened" else "menu closed")
        if open then
            playerIn = 0
            if Input ~= nil then
                pcall(Input.settle)
            end
            for _, k in ipairs({ "ENTER", "BACKSPACE", "HOME", "END", "UP", "DOWN", "LEFT", "RIGHT", "Q", "E" }) do
                was[k] = down(k)
            end
        else
            unblock = 0.3
        end
    end

    if not Screen.state.open then
        if unblock > 0 then
            if menu_key_held() then
                unblock = 0.3 -- the wait starts again once every key is up
            else
                unblock -= dt
            end
            pcall(Controls.block)
        end
        Screen.tick(dt, {})
        return
    end

    hook_game()
    if Game ~= nil then
        Game.next_tick()
    end
    -- What the player carries, for the Drugs tab
    Screen.set_carried(bag)
    Screen.set_keeper(withKeeper and (base ~= nil or not GANGS), false)
    -- What a buyer would take: all that is carried, as far as the pockets have room for his cash
    marketIn -= dt
    if marketIn <= 0 then
        marketIn = 0.5
        Screen.set_cash(if natives() then Goods.cash() else nil)
        show_orders()
        show_houses()
        show_perks()
        if DEBUG then
            show_debug()
        end
    end
    if Screen.fontMisses ~= fontMisses then
        fontMisses = Screen.fontMisses
        log(string.format("font not loaded / %s / %d so far: the nearest loaded size is used", tostring(Screen.fontMissed), fontMisses or 0))
    end
    local request = Screen.tick(dt, read_keys(dt))
    pcall(Controls.block)

    playerIn -= dt
    if playerIn <= 0 and Nav ~= nil then
        playerIn = 0.5
        local ok, valid, x, y = pcall(Nav.player_coords)
        if ok and valid == true then
            Screen.set_player(x, y)
        else
            Screen.set_player(nil, nil)
        end
    end

    if request and request.closed then
        unblock = 0.3
        log("menu closed")
    elseif request and request.deposit then
        -- never more than the stash has room for
        local moved = 0
        if request.deposit == "all" then
            for _, d in ipairs(Screen.drugs) do
                if not Screen.is_locked(d) then
                    moved += store(d, Screen.capacity - (stash[d.id] or 0))
                end
            end
        else
            local d = request.deposit
            moved = store(d, Screen.capacity - (stash[d.id] or 0))
        end
        Screen.toast(if moved > 0 then string.format("Stored %dg in the stash", moved) else "Nothing to store", if moved > 0 then "good" else "warn", "Stash")
    elseif request and request.debug then
        if DEBUG then
            debug_do(request.debug, request.step)
        end
    elseif request and request.sell_toggle then
        -- for sale or not: orders only come for the drugs that are
        local d = request.sell_toggle
        if notSold[d.id] == false then
            notSold[d.id] = nil
            Screen.toast("Buyers ask for " .. (d.short or d.name) .. " again", "good", "For sale")
        else
            notSold[d.id] = false
            for _, o in ipairs(Orders.list) do
                if o.drug.id == d.id then
                    Buyer.unpin(o.id)
                    drop_deal(o.id)
                end
            end
            Orders.drop(d.id)
            show_orders()
            Screen.toast("No more orders for " .. (d.short or d.name), "info", "Not for sale")
        end
        pcall(function()
            vise.storage.set("selling", notSold)
        end)
        Screen.set_selling(notSold)
        log(string.format("selling / %s / %s", d.name, if notSold[d.id] == false then "no" else "yes"))
    elseif request and request.withdraw then
        -- out of the stash, onto the player: only with the keeper
        local d = request.withdraw
        local n = math.min(math.floor(request.grams or 0), stash[d.id] or 0)
        if not (withKeeper and (base ~= nil or not GANGS)) then
            Screen.toast("Go to one of your lockers to take from the stash", "warn", "Stash")
        elseif n < 1 then
            Screen.toast("The stash holds no " .. d.name, "warn", "Stash")
        else
            stash[d.id] = (stash[d.id] or 0) - n
            bag_add(d, n)
            Base.save_stash(stash)
            Screen.set_stash(stash)
            Screen.toast(string.format("Took %dg of %s out of the stash", n, d.short or d.name), "good", "Stash")
            log(string.format("withdrawn / %s / %d / stash %d", d.name, n, stash[d.id]))
        end
    elseif request and request.buy then
        local item, grams = request.buy, request.grams
        local price = Screen.shop_price(item, grams)
        local cash = Goods.cash()
        local what = { drug = item.drug, grams = grams }
        -- Paid by the first of these that holds the whole price: the LC wallet,
        -- the cash in the pockets; failing both, the wallet then BuckMe for the rest.
        if Goods.paying() then
            Screen.toast("One moment: the last payment is still going through", "warn")
        elseif purse >= price then
            purse_add(-price)
            bought(what, price, "your LC wallet")
        elseif cash ~= nil and cash >= price then
            if not Goods.charge(price, what) then
                Screen.toast("The seller could not be paid. Try again.", "warn")
            end
        else
            spend(price, string.format("%dg of %s", grams, item.drug.name), what)
        end
    elseif request and request.drop_order then
        drop_order(request.drop_order)
        marketIn = 0
    elseif request and request.buy_perk then
        buy_perk(request.buy_perk)
    elseif request and request.seller_locked then
        local u = request.seller_locked
        Screen.toast(string.format("%s sells to you from level %d. Levels come with the money your deals bring in.", u.name, u.level or 1), "warn", "Locked")
    elseif request and request.unlock_seller then
        buy_seller(request.unlock_seller)
    elseif request and request.unlock_slot then
        buy_slot()
    elseif request and request.buy_house then
        buy_house(request.buy_house)
    elseif request and request.house_move then
        if DEBUG then
            move_house(request.house_move)
        end
    elseif request and request.transfer then
        if purse < 1 then
            Screen.toast("Your LC wallet is empty", "warn", "Transfer")
        elseif Goods.paying() then
            Screen.toast("One moment: a payment is still going through", "warn", "Transfer")
        elseif Goods.bank(purse) then
            Screen.set_wallet(purse, true)
            log(string.format("transfer asked / $%d", purse))
        else
            Screen.toast("The transfer needs the helper plugin drug-inv.asi", "warn", "Transfer")
        end
    elseif request and request.accept_order then
        mark_order(request.accept_order)
        marketIn = 0
    elseif request and request.cancel_order then
        cancel_order(request.cancel_order)
        marketIn = 0
    elseif request and request.remove_customer then
        -- (1.0.2) the player removes a contact: his order goes with him, and he
        -- holds no grudge (the revenge is for the ones who were let down)
        local name = request.remove_customer
        if Customers.remove(name) then
            for i = #Orders.list, 1, -1 do
                local o = Orders.list[i]
                if o.who == name then
                    Buyer.unpin(o.id)
                    drop_deal(o.id)
                    Orders.take(o.id)
                end
            end
            show_customers()
            show_orders()
            Screen.toast(string.format("%s is no longer a customer. He will not order from you again.", name), "info", "Contact removed")
        end
        marketIn = 0
    elseif request and request.keeper_here then
        local x, y, z = player()
        if base ~= nil and x ~= nil then
            local heading = nil
            local okP, ped = pcall(vise.native.call, "PLAYER::PLAYER_PED_ID", "->h")
            if okP and type(ped) == "string" then
                local okH, h = pcall(vise.native.call, "ENTITY::GET_ENTITY_HEADING", "h->f32", ped)
                heading = if okH and type(h) == "number" then h else nil
            end
            base.keeper = { x = x, y = y, z = z, heading = heading, exact = true }
            Base.save(base)
            keeperIn = 0
            Screen.toast("The keeper will stand here", "good", "Keeper")
            log(string.format("keeper spot / %.1f %.1f %.1f / heading %s", x, y, z, tostring(heading)))
        end
    elseif request and request.capture then
        capture(request.capture)
    elseif request and request.abandon then
        local name = if base then base.name else nil
        abandon()
        Screen.set_base(nil, "unknown")
        if name then
            Screen.toast(name .. " is no longer your base")
        end
    elseif request and request.waypoint then
        local place = request.waypoint
        local ok, set = false, false
        if Nav ~= nil then
            ok, set = pcall(Nav.set_waypoint, place.x, place.y, place.z, 0)
        end
        if ok and set == true then
            Screen.toast("GPS set to " .. place.name, "good", "GPS")
            log("waypoint / " .. place.name)
        else
            Screen.toast("The GPS could not be set", "warn")
            log("waypoint failed / " .. place.name .. " / " .. tostring(set))
        end
    end
end

vise.on_tick(function(dt)
    if failed then
        return
    end
    local ok, err = pcall(step, math.clamp(dt or 1 / 30, 0, 0.25))
    if not ok then
        failed = true
        Screen.close()
        log("stopped after an error. " .. tostring(err))
    end
end)

local drawFailed = false
vise.ui.on_hud(function()
    if drawFailed or failed then
        return
    end
    local ok, err = pcall(Screen.draw, vise.ui)
    if not ok then
        drawFailed = true
        log("drawing stopped after an error. " .. tostring(err))
    end
end)

log(string.format("%s loaded, %d gangs, %d places, base %s. Press %s (controller: RB + D-pad down).", VERSION, #Data.gangs, #Data.places, if base then base.name else "none", KEY))
