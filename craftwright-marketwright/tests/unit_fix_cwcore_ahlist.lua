-- The list at the auction house:
--   what you hold is shared out once: the route's share first, then each guildmate's order, not counted against all
--   a craft nobody has listed is passed over (the button looped on "Check the price" and blocked the rows after it)
--   a material sold one to an auction (not a commodity) is found and bought as one, a click each
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[2840] = { name = "Copper Bar", icon = 1, stack = 20, sell = 2 }
ITEMS[2853] = { name = "Copper Bracers", icon = 5, stack = 1, sell = 20 }
ITEMS[6338] = { name = "Silver Rod", icon = 6, stack = 1, sell = 20 }
RECIPES[2663] = { spell = 2663, name = "Copper Bracers", skill = "Blacksmithing", item = 2853, makes = 1, reagents = { 2840, 2 }, yellow = 50, grey = 60, rank = 1 }
MARKET[2840] = 100; MARKET[2853] = 1; MARKET[6338] = 500
KNOWN[2663] = true
local CW = LoadAddon()
CW.DEFAULT_SHARE = 1
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
CraftwrightDB.autoRefresh = false
CraftwrightDB.buyAhead = true
CraftwrightDB.target = { Blacksmithing = 60 }
FireEvent("PLAYER_LOGIN")
Advance(0.1)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local MW = Marketwright
CW.Replan() Advance(0.1)
CW.UI.Show() Advance(0.1)
CW.S.ctx.ah = true
local route = CW.ForwardNeeds().need[2840]
check(route and route > 0, "set-up: the route needs bars")
-- rows for an item: { [head] = n }
local function buys(id)
  local out, n = {}, 0
  for _, r in ipairs(CW.BuildAHList().rows) do
    if r.kind == "buy" and r.id == id then out[r.head] = r.want n = n + r.want end
  end
  return out, n
end

-- the route and one guildmate's order
CraftwrightDB.orders = { ["Friend-Forever"] = { [2663] = { item = 2853, crafts = 5, buys = { [2840] = 10 } } } }
local b, n = buys(2840)
check(b["For Friend"] == 10 and n == route + 10, "nothing held: the order's 10 and the route's " .. route .. " (got " .. n .. ")")
AddItem(2840, route)
b, n = buys(2840)
check(b["For Friend"] == 10 and n == 10, "holding what the route needs: the order's 10 are still bought (got " .. n .. ")")
AddItem(2840, 4)
b, n = buys(2840)
check(b["For Friend"] == 6 and n == 6, "4 more than the route needs: 6 more for the order (got " .. n .. ")")
AddItem(2840, 6)
b, n = buys(2840)
check(n == 0, "enough for both: nothing to buy (got " .. n .. ")")
-- two guildmates want 10 each, and you hold the route's share and 10 more: one order is covered, not both
CraftwrightDB.orders["Zed-Forever"] = { [2663] = { item = 2853, crafts = 5, buys = { [2840] = 10 } } }
b, n = buys(2840)
check(n == 10 and b["For Zed"] == 10 and not b["For Friend"], "the 10 spare cover the first order only (got " .. n .. ")")
RemoveItem(2840, 100000)
CraftwrightDB.orders = nil

-- no plan (nothing to level): guildmate rows still show, against all you hold
CraftwrightDB.orders = { ["Friend-Forever"] = { [2663] = { item = 2853, crafts = 5, buys = { [2840] = 10 } } } }
local plan = CW.S.plan
CW.S.plan = nil
AddItem(2840, 4)
b, n = buys(2840)
check(b["For Friend"] == 6 and n == 6, "no route: the order less what you hold (got " .. n .. ")")
RemoveItem(2840, 100000)
CW.S.plan = plan
CraftwrightDB.orders = nil

-- a material that is one to an auction: found, then bought, a click each
CraftwrightDB.orders = { ["Friend-Forever"] = { [7795] = { item = 6339, crafts = 2, buys = { [6338] = 2 } } } }
AddItem(2840, route)
CW.S.books[6338] = { t = CW.Now(), list = { { price = 500, qty = 1 }, { price = 520, qty = 1 } }, total = 2, unit = 510, commodity = false }
CW.S.ahList = nil
local L = CW.AHList()
local row
for _, r in ipairs(L.rows) do if r.id == 6338 then row = r end end
check(row and row.kind == "buy", "set-up: a row for the rods")
AHCALLS = {}
local a = CW.AHRowAction(row)
check(a and a.label == "Buy 2 Silver Rod", "the row offers the rods (got " .. tostring(a and a.label) .. ")")
a.run()
check(AHCALLS[#AHCALLS] and AHCALLS[#AHCALLS][1] == "search" and AHCALLS[#AHCALLS][2] == 6338, "a rod is searched for, not asked for as a commodity (got " .. tostring(AHCALLS[#AHCALLS] and AHCALLS[#AHCALLS][1]) .. ")")
check(not CW.S.quote and CW.S.offer and CW.S.offer.id == 6338, "no commodity price is waited for")
MW.AH.Deliver("item", 6338, { { price = 480, qty = 1, buyout = 480, auctionID = 11 }, { price = 520, qty = 1, buyout = 520, auctionID = 12 } }, true)
Advance(0.1)
a = CW.Action()
check(a.kind == "confirm" and a.label:find("Silver Rod"), "the cheapest is offered (got " .. tostring(a.label) .. ")")
MONEY = 1000000
a.run()
check(AHCALLS[#AHCALLS][1] == "bid" and AHCALLS[#AHCALLS][2] == 11, "the click buys it")
FireEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 11)
check(not CW.S.offer, "bought")
check(row.got == 1 and not row.done, "one of two ticked (got " .. tostring(row.got) .. ")")
a = CW.AHRowAction(row)
check(a.label == "Buy 1 Silver Rod", "one to go (got " .. tostring(a.label) .. ")")
-- none listed: the row says so and the list moves on
a.run()
MW.AH.Deliver("item", 6338, {}, true)
Advance(0.1)
check(row.none, "none listed: the row is marked")
check(CW.AHNext(L) ~= row, "and the button moves past it")
-- a commodity still goes the commodity way
CW.S.offer = nil
AHCALLS = {}
CW.S.books[2840] = { t = CW.Now(), list = { { price = 100, qty = 500 } }, total = 500, unit = 100, commodity = true }
CW.BuyNext({ id = 2840, n = 5, cost = 500 }, 1)
check(AHCALLS[#AHCALLS][1] == "start" and CW.S.quote, "a commodity: its price is asked for as before")
CW.CancelPurchase()
CraftwrightDB.orders = nil
RemoveItem(2840, 100000)

-- a craft to list that nobody has listed
MARKET[2853] = 5000
MW.SoldPerDay = function(id) if id == 2853 then return 6, 20 end return nil end
CraftwrightDB.resale = "ah" CraftwrightDB.minListed = 20
CraftwrightDB.made[CW.Char()] = { [2853] = 20 }
AddItem(2853, 20)
CW.Replan() Advance(0.1)
local t = CW.ToList(2853)
check(t and t.n > 0, "set-up: bracers to list")
CW.S.books[2853] = nil
check(CW.ListPrice(t) == nil and select(4, CW.ListPrice(t)) == nil, "no search yet: no price, check it first")
CW.S.ahList = nil
L = CW.AHList()
local first = CW.AHNext(L)
check(first and first.kind == "list" and first.id == 2853, "set-up: the list row is first")
a = CW.AHRowAction(first)
check(a and a.label == "Check the price of Copper Bracers", "first: check the price (got " .. tostring(a and a.label) .. ")")
-- the search answers: none listed
CW.S.books[2853] = { t = CW.Now(), list = {}, total = 0, unit = nil, commodity = false }
local unit, low, own, why = CW.ListPrice(t)
check(unit == false and why == "none", "searched, none listed: its own answer (got " .. tostring(unit) .. ", " .. tostring(why) .. ")")
a = CW.AHRowAction(first)
check(a == nil, "not asked to check the price again (got " .. tostring(a and a.label) .. ")")
check(first.skip == "none listed, no price to go by", "the row says why (got " .. tostring(first.skip) .. ")")
check(CW.AHNext(L) ~= first, "and the button moves on to the rows after it")
-- a vendor paying more still says that
MW.AH.Step = function() return 1 end
MW.AH.PostPrice = function(_, unit) return unit end
CW.S.books[2853] = { t = CW.Now(), list = { { price = 10, qty = 1 } }, total = 1, unit = 10, commodity = false }
first.skip = nil
t.vendor = 4800
local u2, _, _, why2 = CW.ListPrice(t)
check(u2 == false and why2 == nil, "a vendor pays more: as before")

print(fails == 0 and "unit_fix_cwcore_ahlist OK" or ("unit_fix_cwcore_ahlist: " .. fails .. " FAILED"))
