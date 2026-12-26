Leonida Connect 1.4.0
=====================

A drug-dealing mod for GTA VI story mode. Buy from sellers across Leonida,
take orders on your phone-like menu, hand over on the spot, build a list of
customers, and deal with the police and the gangs that notice you.

Press F3 in the game to open the menu.


NEW IN 1.4.0
------------
- Delivery Service replaces Dead Drop: six ranks ($15,000 to $200,000,
  levels 14 to 19). A runner delivers an order out of your stash for 60 %,
  then 75 %, then 85 % of its price; each locker sends one delivery every
  30, 20, then 12 minutes; at the last rank anybody's order can be
  delivered. No stock, no delivery. Ranks of Dead Drop you paid for are
  kept (I and II become III, III becomes IV).
- Eight levels of customer loyalty (there were four), up to Addicted.
- A customer likes two or three drugs and orders those, never a drug you
  took off the orders.
- A customer keeps the same character from one deal to the next, a man or
  a woman like his name.
- Up to ten customers.
- Customers tab: the level, the points and a bar of eight pieces on every
  row.
- Stash tab: the drugs you hold most of come first.
- Sellers have a colour and a letter on the Orders map and in the Profile
  tab.
Updating: run install.bat again, your save is kept.

NEW IN 1.3.0
------------
- Orders tab: a map of the roads with a numbered pin for every order, your
  position and the way to the order in focus. Every card shows his price,
  the profit and the total; the list scrolls with the arrows.
- Eight order slots (there were five): $50,000, $100,000 and $200,000 for
  the last three.
- Stash tab: the chart and the rings show what you carry; a switch (Up from
  the first row of cards) shows the stash.
- Controller support: RB + D-pad down opens and closes the menu, and the
  hints on the screen name the buttons of whatever you used last.
- Gang ambushes are a hunt: gangsters on both sides of you, 4 to 12 of them
  with your heat with that gang (6 from 40, 8 from 80, 12 at 100). They do
  not let you run, the only way out is to kill them all. When the last one
  falls, a coin is tossed: your heat with that gang goes down, or up.
- The police notice your deals a little more with every level.
- Buyers wait by the nearest road, not on a roof.

NEW IN 1.1.0
------------
- Twenty dealer levels, drugs and sellers that come with the levels.
- A Perks tab: eight perks in three ranks.
- Customer loyalty, GANG TURF orders, police stations that watch their
  surroundings, shorter trips.
Updating from 1.0.0: your level is worked out again from what you earned, on
the new scale of twenty. The sellers you paid for stay open. A drug above
your new level is locked until you reach it; what you already hold of it
stays yours to sell.


REQUIREMENTS
------------
- GTA VI 1.0.2.1 on PC, run with VODKA and its script extender VISE.
Nothing else to download: the helper plugin the mod needs, drug-inv.asi (by
sylvester, from his Vice Hustling mod), is in this zip and install.bat puts
it in VODKA\plugins. The mod uses it to take money from your pockets or your
BuckMe account, to send your earnings to BuckMe, and to stand the lockers in
the world. If you have Vice Hustling, your own drug-inv.asi is kept as it is
(the mod was tried with version 0.59.0).

The mod was built and tried on one setup only. Expect rough edges.


INSTALL
-------
1. Unpack the whole zip inside your VODKA folder (you get VODKA\LeonidaConnect).
2. Close the game. Run install.bat.
   - If the zip is somewhere else, the installer asks for the VODKA folder.
   - If the Perpetuity mod is installed, the installer offers to set it aside:
     it opens with F3 too.
3. Start the game. Once you can move around, press F3.

To remove the mod, run uninstall.bat. Your save is kept
(VODKA\scripts\.data\leonida_connect.json), and so is drug-inv.asi, which
Vice Hustling may be using: delete VODKA\plugins\drug-inv.asi by hand if you
do not have that mod.


KEYS
----
                       keyboard      controller
  Open or close        F3            RB + D-pad down
  Previous / next tab  Q / E         LB / RB
  Move                 Arrows        D-pad
  Choose               Enter         A
  Back                 Backspace     B
  At a seller, a buyer or a locker (BUY, SELL, STASH): the game's own prompt.
The hints on the screen name the keys or the buttons, whichever you used last.


HOW IT PLAYS
------------
1. Buy. Kurt Cobain, in Key Lento, sells to you from the start. Go to him
   (Profile tab, "Set GPS"), press F, choose a drug and a quantity. You pay
   about half the market price, from your cash, the LC wallet or BuckMe.
2. Take an order. The Orders tab lists buyers: what they want, how much, at
   what share of the market price, how far. "Mark on map" puts the buyer on
   your map; several can be marked at once.
3. Deliver. Go to the marker, press F on the buyer. The money goes to your
   LC wallet (Profile tab), from where you can send it to BuckMe.
4. Grow. Deal money raises your level, which brings new drugs and new
   sellers; the wallet (then BuckMe, if it is short) pays for lockers,
   order slots and perks.

What you carry is lost if you die.


WHAT THERE IS TO UNLOCK
-----------------------
Levels. Twenty of them, earned with the dollars your deals bring in. Each one
makes buyers pay 1 % more, orders bigger, and dearer drugs and larger orders
more common. Drugs and sellers come with the levels: nothing to pay for them.
   1 Corner Boy     $0           Vape Oil, Purple Drank
   2 Lookout        $500
   3 Runner         $1,200
   4 Street Dealer  $2,200       Weed
   5 Hustler        $3,500       Shrooms
   6 Pusher         $5,500       Joe Exotic (seller)
   7 Dealer         $8,000
   8 Trapper        $12,000      Acid
   9 Supplier       $17,000      Anabolics
  10 Plug           $25,000
  11 Distributor    $35,000      DJ Khaled (seller)
  12 Trafficker     $50,000      Percocets
  13 Lieutenant     $70,000      Crystal
  14 Underboss      $100,000     Pablo (seller)
  15 Shot Caller    $140,000     Ecstasy
  16 Boss           $200,000
  17 Baron          $300,000     Cocaine
  18 Drug Lord      $450,000
  19 Cartel Boss    $700,000
  20 Kingpin        $1,000,000

Sellers (Profile tab)
  Kurt Cobain   level 1    Key Lento      Vape Oil, Purple Drank, Weed, Shrooms, Acid
  Joe Exotic    level 6    Kelly County   Weed, Shrooms, Acid, Anabolics, Percocets
  DJ Khaled     level 11   La Perle       Weed, Acid, Anabolics, Percocets, Crystal
  Pablo         level 14   Ocean Beach    Percocets, Crystal, Ecstasy, Cocaine
  Joe Exotic is 10 % cheaper than Kurt on the drugs they share, and DJ Khaled
  10 % cheaper than Joe Exotic.

Lockers (Profile tab): where your stash is. One stash, shared by all of them;
each locker adds room for every drug. Press F at a locker to store or take out.
  Ill-Eagle Fireworks      free      Key Lento        250 g
  Pearl House Hair Salon   $3,000    Port Gellhorn    500 g
  La Reina Lavanderia      $10,000   Crosstown        1 kg
  Atlantic Court Garage    $25,000   Ocean Beach      2 kg

Order slots (Orders tab): one to start, then seven more to buy: $1,000,
$4,000, $10,000, $25,000, $50,000, $100,000, $200,000.
Each empty slot waits for its own next order.

Perks (Perks tab): what the money is for. Eight perks, three ranks each (six for Delivery Service).
Each rank has its price and opens at a level of its own: the strongest perks
come late and cost more.

  Word of Mouth      orders come 15 / 30 / 45 % sooner
                     $5,000 / $10,000 / $20,000        levels 3 / 7 / 12
  Close to Home      new orders are 15 / 30 / 45 % closer to you
                     $5,000 / $10,000 / $20,000        levels 4 / 9 / 14
  Police Radar       an order shows how watched its area is (a word, then
                     the chance), then 30 % fewer of your deals are seen
                     $20,000 / $50,000 / $100,000      levels 9 / 13 / 17
  Hidden Pockets     dying, you keep 25 / 50 / 75 % of what you carry
                     $5,000 / $25,000 / $100,000       levels 6 / 11 / 16
  Street Diplomacy   20 / 40 / 60 % less heat from a deal on a gang's turf
                     $5,000 / $25,000 / $100,000       levels 8 / 12 / 16
  Smooth Talker      buyers pay 3 / 6 / 10 % more
                     $10,000 / $30,000 / $60,000       levels 10 / 14 / 18
  Sixth Sense        an order shows its trap risk (a word, then the
                     figure), then you walk away from half of the traps
                     $20,000 / $50,000 / $100,000      levels 12 / 15 / 18
  Delivery Service   (it was Dead Drop) a button on an order (Orders tab):
                     if your stash holds the whole order, a runner delivers
                     it from a locker for a share of its price; each locker
                     sends one delivery, then waits. Six ranks:
                       I    customers' orders, 60 %, 30 minutes per locker
                       II   20 minutes per locker
                       III  75 % of the price
                       IV   12 minutes per locker
                       V    85 % of the price
                       VI   orders of people who are not customers too
                     $15,000 / $30,000 / $50,000 / $80,000 / $125,000 /
                     $200,000                     levels 14 to 19
                     Ranks of Dead Drop already paid for are kept: I and II
                     become III, III becomes IV.


ORDERS
------
- Buyers only ask for drugs you can get: open at your level, and sold by
  a seller who sells to you.
- In the Stash tab, "For sale" says which drugs you sell. Selling few drugs,
  or only dear ones, means longer waits.
- A share of the market price of 125 % or more is rare: it is shown in yellow.
- No order is further than 5 km as the crow flies, 4 km from level 8 on.
  A customer waits within 1.5 km of you.
- Delivering less than the buyer asked for still sells what you have.
- GANG TURF orders: now and then somebody new waits on the turf of a gang
  whose place is close to you. He is near and pays 125 to 150 % of the
  market price, but the deal raises your heat with that gang a lot.


CUSTOMERS
---------
Most buyers order once. After an order delivered in full, one in four comes
back as a customer (ten at most). A customer has points, from 0 to 100: he
starts at 20, a full order adds 10, an order delivered short takes 15 away.
The points make eight levels of loyalty, each one worth more:
  New        0 points    orders now and then
  Familiar   13 points   pays 2 % more, orders 10 % more
  Regular    25 points   pays 5 % more, orders 25 % more
  Trusted    38 points   pays 7 % more, orders 35 % more
  Loyal      50 points   pays 10 % more, orders 50 % more
  Devoted    63 points   pays 12 % more, orders 65 % more
  Hooked     75 points   pays 14 % more, orders 80 % more
  Addicted   88 points   pays 15 % more, orders twice as much
Each level also orders more often than the one before. A customer likes two
or three drugs and orders those, among the ones you have for sale; he never
asks for a drug you took off the orders. He keeps the same face from one deal
to the next.
A customer waits within 1.5 km of you. You can remove one from your contacts
(Customers tab: hold Enter on the red button).

At 0 points a customer is gone, and he does not let it go: some minutes
later he is back with armed friends.


TROUBLE
-------
Police. A deal with a one-time buyer may be seen. Never with a customer.
The chances below are doubled within 700 m of a police station, a quarter
higher within 1.5 km, and a quarter lower anywhere else.
  The chance grows with every level: 4 % of the deals at level 1, 18 % at
  level 20.
  Levels 1 to 7     2 stars   2 officers close to you
  Levels 8 to 20    3 stars   4 officers

Gangs. A deal within 700 m of a gang's place is on its turf and raises your
heat with that gang (it cools down by one point every two minutes). The
detail of an order says whose turf the buyer waits on, and your heat there.

Ambush. A deal with a one-time buyer may be a trap: 2 % of them anywhere, up
to 47 % on the turf of a gang where your heat is at 100. There is no buyer.
- On nobody's ground: three or four armed robbers.
- On a gang's turf: six of its men, three on your left and three on your
  right, and its people in the street around you join in. They hunt you: if
  you run, they catch up. The only way out is to kill them all. Then a coin
  is tossed: the gang backs off (your heat drops by 30) or wants payback
  (it rises by 20).


KNOWN LIMITS
------------
- Attackers and officers carry the one weapon set known for this game
  version (a police sidearm).
- The look of sellers and buyers is drawn by the game from a model: it can
  change from one visit to the next.
- A font limit in VISE can make some text fall back to a nearby size.


CREDITS
-------
- Helper plugin drug-inv.asi (included unchanged, version 0.59.0) and the
  numbers of the game's drug items: the Vice Hustling mod, by sylvester,
  CC BY-NC 4.0 (https://creativecommons.org/licenses/by-nc/4.0/). See
  plugins\drug-inv-LICENSE.txt. Leonida Connect is free and must stay free.
- Places and map positions: GTA VI Landmarks Data, gtadb.org and all
  contributors, CC BY 4.0 (https://map.gtadb.org).
- Outline of the land on the Orders map: from the catalogue of the
  Perpetuity mod by wShimp.
- Roads on the Orders map: from the street data of Leonida Map by ShikoMT
  (https://github.com/ShikoMT/leonida-map-gtavi).
- Font: Montserrat, SIL Open Font License (see scripts\LCFonts\OFL.txt).
- Script libraries of VODKA / VISE (npc_director, prompt_helpers, world_nav,
  ui_kit).

This is a fan-made mod, not affiliated with Rockstar Games or Take-Two.
The sellers' names are a joke: nobody real has anything to do with it.
