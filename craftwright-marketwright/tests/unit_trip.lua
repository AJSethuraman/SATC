-- Fewer trips: a little spare for chancy steps, the next steps' materials while at the auction house, and the nearer
-- of the auction house and a vendor first
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[2840] = { name = "Copper Bar", icon = 1, stack = 20, sell = 2 }
ITEMS[2853] = { name = "Copper Bracers", icon = 5, stack = 1, sell = 20 }
ITEMS[2835] = { name = "Rough Stone", icon = 3, stack = 20, sell = 1 }
ITEMS[3470] = { name = "Rough Grinding Stone", icon = 4, stack = 20, sell = 2 }
ITEMS[2880] = { name = "Weak Flux", icon = 2, stack = 20, sell = 25 }
RECIPES[2663] = { spell = 2663, name = "Copper Bracers", skill = "Blacksmithing", item = 2853, makes = 1, reagents = { 2840, 2, 2880, 1 }, yellow = 50, grey = 60, rank = 1 }
RECIPES[3326] = { spell = 3326, name = "Rough Grinding Stone", skill = "Blacksmithing", item = 3470, makes = 1, reagents = { 2835, 2 }, yellow = 58, grey = 70, rank = 1 }
MARKET[2840] = 100; MARKET[2835] = 300; MARKET[2853] = 1; MARKET[3470] = 1
VENDOR[2880] = 10
KNOWN[2663] = true KNOWN[3326] = true
QVENDORS[2880] = { 3365 }
QMODS.Townsfolk = QMODS.Townsfolk or {}
QMODS.Townsfolk.townsfolk = { Auctioneer = { 8001 }, Banker = { 8004 } }
QNPCS[8001] = { name = "Auctioneer Stampi", subName = "Auctioneer", spawns = { [1638] = { { 45.0, 55.0 } } }, friendlyToFaction = "H" }
QNPCS[3365] = { name = "Karolek", subName = "Trade Goods", spawns = { [1638] = { { 40.0, 60.0 } } }, friendlyToFaction = "H" }
local CW = LoadAddon()
assert(loadfile(MW_ROOT .. "/Vendor.lua"))("Marketwright", {})   -- merchants: Marketwright reads and keeps them
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
CraftwrightDB.target = { Blacksmithing = 65 }
FireEvent("PLAYER_LOGIN")
Advance(0.1)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
CW.Replan() Advance(0.1)
local steps = {}
for _, st in ipairs(CW.S.plan.steps) do steps[#steps + 1] = st.spell .. " " .. st.from .. "-" .. st.to .. " x" .. string.format("%.1f", st.crafts) end
print("  route: " .. table.concat(steps, ", "))
check(CW.S.plan.steps[1].spell == 2663 and CW.S.plan.steps[2] and CW.S.plan.steps[2].spell == 3326, "bracers, then stones")

-- a chancy step: spare to buy
local c = CW.Current()
print(("  bracers: %d crafts on average, getting enough for %d"):format(c.need, c.get))
check(c.get > c.need, "spare for bad luck")
local bars
for _, b in ipairs(c.buys) do if b.id == 2840 then bars = b end end
check(bars and bars.n == 2 * c.get and bars.spare == 2 * c.spare, "bars for the spare crafts too")

-- the auction house is nearer than the flux vendor: there first
PLAYER_X, PLAYER_Y = 500, 500
Advance(4)
local a = CW.Action()
print("  near the AH: " .. a.label .. " | " .. (a.sub or ""))
check(a.label == "Go to the auction house" and a.sub:find("then Karolek"), "the auction house first, then the vendor")
-- standing by the vendor: the vendor first
PLAYER_X, PLAYER_Y = 405, 595
Advance(4)
a = CW.Action()
print("  near the vendor: " .. a.label)
check(a.label == "Go to Karolek", "the vendor first (got " .. a.label .. ")")

-- at the auction house with the bracers' bars: the stones for the next step too
AddItem(2840, 2 * c.get) AddItem(2880, c.get)
CW.S.ctx.ah = true
a = CW.Action()
print("  at the AH: " .. a.label .. " | " .. (a.sub or ""))
check(a.label:find("Rough Stone") and a.sub:find("later steps"), "buys the next step's stone while here")
-- buying the list: one click each; the expected price is paid by itself, a dearer one waits for a click
CraftwrightDB.buyAhead = true
a = CW.Action()
local before = #AHCALLS
a.run()
check(AHCALLS[#AHCALLS][1] == "start", "first click asks for a price")
a = CW.Action()
print("  asking: " .. a.label .. " | " .. (a.sub or ""))
local q = AHCALLS[#AHCALLS]
FireEvent("COMMODITY_PRICE_UPDATED", 900, 900 * q[3])   -- three times what was expected
Advance(0.5)
a = CW.Action()
print("  dear: " .. a.label .. " | " .. (a.sub or ""))
check(a.kind == "warn" and a.label:find("^Pay") and AHCALLS[#AHCALLS][1] ~= "confirm", "a much dearer price waits for a click")
Advance(0.4)
a.run()
check(AHCALLS[#AHCALLS][1] == "confirm", "clicked: paid")
-- the game won't take a payment without a click (said while the payment is out): from then on, a click each
FireEvent("ADDON_ACTION_BLOCKED", "Craftwright", "C_AuctionHouse.ConfirmCommoditiesPurchase()")
check(CraftwrightDB.confirmByClick, "payments by click from now on")
CW.ConfirmPurchase()
check(AHCALLS[#AHCALLS][1] == "confirm" and CW.S.quote.confirmed, "the click pays")
FireEvent("COMMODITY_PURCHASE_SUCCEEDED")
CraftwrightDB.buyAhead = false
a = CW.Action()
check(not a.label:find("Rough Stone"), "setting off: not")
-- a route that started by itself ends when it isn't wanted any more
CW.S.ctx.ah = false
CraftwrightDB.autoTravel = true
CW.EndRoute()
RemoveItem(2840, 1000) RemoveItem(2880, 1000)
CW.Replan() Advance(4)
check(CW.S.route and CW.S.route.auto, "a trip started by itself (got " .. tostring(CW.S.route and CW.S.route.name) .. ")")
AddItem(2840, 40) AddItem(2880, 20)
FireEvent("BAG_UPDATE_DELAYED")
Advance(4)
check(not CW.S.route, "what was needed turned up: the trip ended (still " .. tostring(CW.S.route and CW.S.route.name) .. ")")
-- two quick presses at a vendor buy once
MERCHANT = { { id = 2880, price = 10, stack = 1 } }
CW.S.ctx.merchant = true
local buys = 0
local real = BuyMerchantItem
BuyMerchantItem = function() buys = buys + 1 end   -- they land a moment later in the game
CW.BuyFromMerchant(2880, 5)
CW.BuyFromMerchant(2880, 5)
check(buys == 1, "a second press before they land buys nothing (" .. buys .. " buys)")
BuyMerchantItem = real
print(fails == 0 and "TRIP OK" or (fails .. " TRIP FAILURES"))
