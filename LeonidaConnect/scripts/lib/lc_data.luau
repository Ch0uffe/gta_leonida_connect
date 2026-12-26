-- Leonida Connect data: the gangs of Leonida and the places they hold.
-- Coordinates are GTA VI world metres (x east, y north).
return{
-- What the stash of the base can hold: the game's own drug items. `hash` is the
-- item's number in the game's inventory (from the Vice Hustling mod by sylvester,
-- CC BY-NC 4.0), `unit` is shown after a quantity. One item of the game is shown
-- as one gram: not exact (Vice Hustling counts an item as an ounce), but simple.
-- `unlock`: the player's level from which the drug can be bought, stored and sold.
-- `price`: the market price of a gram, in dollars: what a buyer pays before any
-- bonus. The prices follow the story: the two drugs of the start are worth a
-- few dollars, so that the first chapter stays poor (a deal makes a few
-- hundred dollars at most), and the last ones are worth hundreds. They are
-- the mod's own and have nothing to do with what the game's fences pay.
drugs={
{id="weed",name="Weed",hash=0xbefb879f,unit="g",color=0x7BD66B,price=35,unlock=4,kind="Plants"},
{id="cocaine",name="Cocaine",hash=0xe60d02f5,unit="g",color=0xF2F2F2,price=500,unlock=17,kind="Powders"},
{id="crystal",name="Crystal",hash=0x446b2ffd,unit="g",color=0x7FD6F5,price=275,unlock=13,kind="Crystals"},
{id="ecstasy",name="Ecstasy",hash=0xed5fee9f,unit="g",color=0xFF8FC7,price=325,unlock=15,kind="Pills"},
{id="acid",name="Acid",hash=0x1447376b,unit="g",color=0xF5E663,price=90,unlock=8,kind="Tabs"},
{id="shrooms",name="Shrooms",hash=0x849efa14,unit="g",color=0xC9A27A,price=42,unlock=5,kind="Plants"},
{id="percocets",name="Percocets",hash=0x8f9d8cfa,unit="g",color=0x8A9EFF,price=225,unlock=12,kind="Pills"},
{id="anabolics",name="Anabolics",hash=0xb86e6a13,unit="g",color=0xFF9E42,price=105,unlock=9,kind="Vials"},
{id="drank",name="Purple Drank",hash=0x2344ad8c,unit="g",color=0xBD99FF,price=10,unlock=1,kind="Liquids"},
{id="vape",name="Cannabis Vape Oil",short="Vape Oil",hash=0xb09043fb,unit="g",color=0x42D9DB,price=15,unlock=1,kind="Liquids"},
},
-- Who sells drugs to the player, and where. `stock`: the drugs sold there (a
-- drug is sold only once the player's level has unlocked it). `buy`: the share
-- of a drug's price that the seller asks; `shares` (optional): his share for
-- some drugs, where he is cheaper than the others (Joe Exotic 10 % under Kurt, DJ Khaled 10 % under Joe Exotic). `level`: the player's level from which he sells (1.0.3: it was a price
-- to pay); until then he is not on the map. The spot is where the map says; the
-- seller stands on the walkable ground nearest to it.
sellers={
{id="hippie",name="Kurt Cobain",level=1,x=-2965,y=-6372,z=5,buy=0.5,stock={"vape","drank","weed","shrooms","acid"},
 models={"a_m_x_aa_ruralhippie_casual_mixed_low_00","a_f_x_aa_ruralhippie_casual_mixed_low_00","a_m_y_aa_hipsterarty_casual_mixed_mid_00","a_m_x_kl_genshopkeeper_00","cmp_safeh_m_00"}},
{id="redneck",name="Joe Exotic",level=6,x=-5265,y=3590,z=5,buy=0.5,shares={weed=0.45,shrooms=0.45,acid=0.45},stock={"weed","shrooms","acid","anabolics","percocets"},
 models={"a_m_x_aa_trailerpark_mixed_mixed_low_00","a_m_x_aa_trailerpark_casual_xxl_low_00","a_m_x_aa_swampfolk_casual_mixed_low_00","a_m_x_aa_genpopredneckrural_00","a_m_x_kl_genshopkeeper_00","cmp_safeh_m_00"}},
-- La Perle, in Vice City (the third chapter): a member of San4San, the Haitian gang of the district.
{id="trapper",name="DJ Khaled",level=11,x=-891,y=1472,z=5,buy=0.5,shares={weed=0.405,acid=0.405},stock={"weed","acid","anabolics","percocets","crystal"},
 models={"cs_boobie_ike","g_m_m_san4san_00","a_m_y_aa_hiphop_casual_mixed_mid_00","a_m_x_kl_genshopkeeper_00","cmp_safeh_m_00"}},
-- The east side of Vice City: the one who has everything. A boss of La Polilla Negra (the Colombian cartel), or an elegant passer-by.
{id="pablo",name="Pablo",level=14,x=1649,y=414,z=5,buy=0.5,stock={"percocets","crystal","ecstasy","cocaine"},
 models={"g_m_m_polillanegra_ldr_00","g_m_m_guardia_ldr_00","a_m_x_aa_daywearelegant_mixed_mixed_high_00","a_m_m_aa_corporate_formal_mixed_high_00","a_m_x_kl_genshopkeeper_00","cmp_safeh_m_00"}},
},
gangs={
{id="S4S",color=0xFF75BA,name="San4San",kind="Haitian street gang",home="La Perle"},
{id="M7",color=0xFF9E42,name="M7",kind="Salvadoran street gang",home="Hamlet"},
{id="Kingfishers",color=0x45C4FF,name="Kingfishers",kind="Smuggling gang",home="Grassrivers"},
{id="FinalChapter",color=0xBD99FF,name="Final Chapter",kind="Motorcycle club",home="Ambrosia"},
{id="Kolt",color=0xEDDE5E,name="Kolt & Associates",kind="Criminal clan",home="Port Gellhorn"},
{id="Polilla",color=0x42D9DB,name="La Polilla Negra",kind="Colombian cartel",home="Mariana County"},
{id="PTT",color=0xA3DB54,name="PTT Youngin$",kind="Street gang",home="Southside"},
{id="Guardia",color=0x8A9EFF,name="Guardia Brothers",kind="Cuban mob",home="Little Cuba and Balsero"},
{id="Independent",color=0xDEDBD6,name="Independent crews",kind="Unaffiliated crews",home="Across Leonida"},
},
-- The stash houses: places bought in the Stash houses tab. The stash is one
-- inventory shared by all of them; each house adds `grams` to what it holds of
-- every drug. `cost` 0: owned from the start. `area`: shown under the name.
-- `exact`: x and y are where the locker stands (no search for walkable ground,
-- only for the height of the ground); `ground`: z is the ground already;
-- `heading`: the way it is turned.
-- They are closed shop fronts picked by the user, at the X/Y he read in game.
-- With the Debug tab on, "Move here" in the Stash houses tab moves one (the new
-- spot is written to vise.log).
-- (1.0.6) The police stations of the map (GTA VI Landmarks Data, gtadb.org and
-- contributors, CC BY 4.0). A deal near one of them is more likely to be seen.
police={
{name="Vice City Police Department",area="Tequesta",x=-1253,y=-1412},
{name="Vice Beach Police Department",area="Ocean Beach",x=1495,y=400},
{name="Vice Beach Police",area="Washington Beach",x=1383,y=2579},
{name="Belville Police",area="Belville",x=-1452,y=2861},
{name="Leonard County Sheriff's Office",area="Belville",x=-1568,y=2538},
{name="Leonard County Sheriff's Office",area="Waning Sands",x=-26,y=4261},
{name="Waning Sands Police Department",area="Waning Sands",x=144,y=4109},
{name="Ambrosia Police Department",area="Ambrosia",x=-2839,y=4266},
{name="Hamlet Police Department",area="Hamlet",x=-2646,y=-3531},
{name="City Hall & Police Dept",area="Watson Bay",x=-4989,y=-3376},
{name="Port Gellhorn Police",area="Port Gellhorn",x=-6210,y=3055},
{name="Capri Police Station",area="Capri",x=-7042,y=193},
},
houses={
-- Ill-Eagle Fireworks: the locker the player placed by hand (vise.log, 2026-12-25: "the locker placed here"); z is its foot.
{id="fireworks",name="Ill-Eagle Fireworks",area="Key Lento",cost=0,grams=250,x=-2133.98,y=-5525.63,z=4.06,heading=1.2,exact=true,ground=true},
-- Pearl House Hair Salon, Port Gellhorn: the locker the player placed by hand, next to the door (vise.log, 2026-12-25); z is its foot.
{id="pearl",name="Pearl House Hair Salon",area="Port Gellhorn",cost=3000,grams=500,x=-6323.90,y=3285.64,z=4.47,heading=1.6,exact=true,ground=true},
-- La Reina Lavanderia, Crosstown: the locker the player placed by hand (vise.log, 2026-12-25); z is its foot.
{id="vc1",name="La Reina Lavanderia",area="Crosstown, Vice City",cost=10000,grams=1000,x=-733.06,y=913.21,z=2.04,heading=3.2,exact=true,ground=true},
-- Next to the Atlantic Court Garage, Ocean Beach: the locker the player placed by hand (vise.log, 2026-12-25); z is its foot.
{id="vc2",name="Atlantic Court Garage",area="Ocean Beach, Vice Beach",cost=25000,grams=2000,x=1825.85,y=1024.37,z=2.84,heading=1.6,exact=true,ground=true},
},
-- `keeper` (optional): where the keeper of the stash stands when the place is the base.
places={
{name="Casa Guardia",gang="Guardia",x=-1127.6,y=389.3,z=8},
{name="Cigar Import Front",gang="Independent",x=-1065,y=1258.8,z=6},
{name="Illegal Sneaker Trade",gang="S4S",x=-995.6,y=1490.6,z=5.5},
{name="JanJak's Garage",gang="S4S",x=-1263.9,y=1202.3,z=5.5,keeper={x=-1274,y=1212}},
{name="Kamar Devon Community Center",gang="PTT",x=-1680.6,y=-1968.8,z=13.6},
{name="La Perle Trap House",gang="S4S",x=-783.2,y=1707.5,z=4.8},
{name="Leonida Carrier Warehouse",gang="Independent",x=-2341.3,y=692.8,z=4.5},
{name="Parlor Apartments",gang="S4S",x=-1333.2,y=699.4,z=4},
{name="Saber Shipping Facility",gang="Guardia",x=-1537,y=579.3,z=4.4},
{name="Saber Shipping Yard",gang="Guardia",x=-1417.7,y=181.4,z=3.5},
{name="Slator Towing Inc",gang="Independent",x=-1426.6,y=-1343.4,z=4.9},
{name="Sound4Sound Studio",gang="S4S",x=-390,y=1920.5,z=3.6},
{name="Southside Trap House",gang="PTT",x=-1713.2,y=-2158.6,z=7.5},
{name="Brooks Boatworks",gang="Kolt",x=-6548,y=4338.2,z=3.5},
{name="June Warehouse",gang="Kolt",x=-6492.8,y=3557.9,z=4.3},
{name="Kingpin Bowling",gang="Kolt",x=-6380.4,y=3215.5,z=4.2},
{name="La Cascara Motel",gang="Kolt",x=-6853.4,y=3958.9,z=5.7},
{name="Stash House",gang="Kolt",x=-6355.4,y=4324.6,z=13.3},
{name="Fishing Shacks",gang="Kingfishers",x=-4497.9,y=-4433.2,z=4.4},
{name="Manatee Motel",gang="Kingfishers",x=-3008.1,y=-4114.9,z=3},
{name="Mill Station Radar Base",gang="Independent",x=-4941.5,y=-2545.4,z=3},
{name="Sunrise RV Park",gang="Kingfishers",x=-3473.7,y=-4487.4,z=3},
{name="Chatfield Storage & Logistics",gang="Independent",x=124.9,y=359.2,z=7.5},
{name="Ocean Beach Lab",gang="Independent",x=1814,y=602.5,z=4.5},
{name="Vespucci Mansion",gang="Independent",x=495.5,y=1212.7,z=3},
{name="Biker Hideout",gang="FinalChapter",x=-2012.4,y=3915.4,z=25.8},
{name="Farm Fix Meth Lab",gang="FinalChapter",x=-1196.8,y=3721.2,z=35.4},
{name="Hog Stars Garage",gang="FinalChapter",x=-2763.5,y=4062.6,z=23.6},
{name="Irons Building Supply",gang="FinalChapter",x=-3017.3,y=3963.1,z=25.4},
{name="Exotic Animals Front",gang="Independent",x=-2453.3,y=-5979.6,z=4.4},
{name="Palmer Fishing Warehouse",gang="Polilla",x=-5349.1,y=-3135.2,z=5.5},
{name="Nova Auto Junkyard",gang="M7",x=-2473.7,y=-3406.7,z=9.3},
{name="Weed Grow",gang="M7",x=-1356,y=7112.8,z=32.3},
{name="Watson Bay Safehouse",gang="Polilla",x=-4569.8,y=-2935.7,z=0},
{name="Industrial Weed Grow",gang="Independent",x=-5334,y=-1167.1,z=41.5},
{name="Gas Station Meth Front",gang="Independent",x=-3375,y=2821.6,z=12.8},
{name="Carter Mining Boathouse",gang="Independent",x=-3886.3,y=8594.9,z=6.2},
{name="Walker Farm",gang="Independent",x=-4709.6,y=4151.1,z=43.8},
},
-- Outline of Leonida as closed loops of x,y pairs (world metres).
-- Shape, gang names and place coordinates are taken from the catalogue of the
-- Perpetuity mod by wShimp; credit it if this mod is ever shared.
coast={
{-3909,8864,-3500,8818,-3136,8455,-2500,8318,-1818,8364,-1318,8045,-636,7091,-409,6545,-455,5955,-136,5591,364,5364,636,4909,818,4045,1273,3318,1000,2909,545,2955,409,2318,91,1727,273,1364,727,1227,455,909,591,227,273,-318,409,-773,182,-1091,-545,-1364,-682,-2000,-1136,-2364,-1545,-2455,-1773,-2818,-1545,-3545,-1864,-3818,-2409,-3864,-2591,-4409,-3045,-4818,-3636,-4864,-3955,-4591,-4545,-4682,-4773,-4409,-4636,-3864,-5273,-3545,-5682,-3227,-5727,-2864,-5364,-2500,-5864,-1864,-5636,-1000,-6045,-591,-6636,-545,-7591,-91,-7545,364,-6955,1000,-7455,1455,-8318,1591,-8636,2136,-8273,2591,-7409,2955,-7045,3273,-7136,3955,-7636,4455,-7682,4909,-6955,5409,-6182,5591,-6000,6318,-5591,7045,-4682,7409,-4318,7909,-4273,8545,-3909,8864},
{1364,2682,1773,2636,2182,1955,2364,818,2227,-136,1864,-682,1455,-136,1000,455,955,1545,1364,2682},
{-2091,-4955,-1727,-5364,-1955,-5909,-2864,-6636,-3500,-7045,-4227,-7182,-4591,-6909,-3636,-6682,-2955,-6227,-2682,-5500,-2091,-4955},
{-6091,-6000,-6091,-6545,-6909,-7364,-7500,-7136,-6864,-6591,-6545,-6000,-6091,-6000},
{-3273,6818,-2773,7273,-2000,7182,-1864,6909,-2273,6500,-3045,6545,-3273,6818},
},
}
