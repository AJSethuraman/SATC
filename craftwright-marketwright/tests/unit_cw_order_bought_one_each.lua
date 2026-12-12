-- A material sold one to an auction (a rod), bought for a guildmate's order: counted to the order only when it was
-- bought from that order's own row. Bought from the route's row for the same rod, it is the route's, even though the
-- "For <name>" row comes first in the list (question 18, the commodity case is unit_cw_order_bought.lua).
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
CraftwrightDB.target = { Blacksmithing = 60 }
FireEvent("PLAYER_LOGIN")
Advance(0.1)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local MW = Marketwright
CW.Replan() Advance(0.1)
CW.UI.Show() Advance(0.1)
CW.S.ctx.ah = true
MONEY = 1000000
CW.S.books[6338] = { t = CW.Now(), list = { { price = 500, qty = 1 }, { price = 520, qty = 1 } }, total = 2, unit = 510, commodity = false }

-- buy one rod from `row` of the list, start to finish
local aid = 10
local function buyOne(row)
  CW.S.offer = nil
  local a = CW.AHRowAction(row)
  a.run()
  aid = aid + 1
  MW.AH.Deliver("item", 6338, { { price = 480, qty = 1, buyout = 480, auctionID = aid } }, true)
  Advance(0.1)
  CW.BuyOffer()
  FireEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", aid)
  Advance(0.1)
end

-- the list as the auction house builds it: the order's row first, then the route's
local function list()
  local orderRow = { kind = "buy", id = 6338, n = 1, want = 1, head = "For Friend", steps = { "For Friend" }, first = 0, order = "Friend-Forever" }
  local routeRow = { kind = "buy", id = 6338, n = 1, want = 1, head = "Step 1", steps = { "Step 1" }, first = 1 }
  CW.S.ahList = { rows = { orderRow, routeRow }, job = false, rebuilds = 0 }   -- no job on: kept as it is
  return orderRow, routeRow
end

CraftwrightDB.orders = { ["Friend-Forever"] = { [7795] = { item = 2853, crafts = 1, buys = { [6338] = 1 } } } }
local orderRow, routeRow = list()
buyOne(routeRow)
check(not CW.S.offer, "set-up: the rod was bought")
check(routeRow.got == 1 and routeRow.done, "the route's row is ticked (got " .. tostring(routeRow.got) .. ")")
check(not orderRow.done, "the order's row is not")
check(not (CraftwrightDB.ordersBought and CraftwrightDB.ordersBought["Friend-Forever"]), "nothing counted to the order")

-- bought from the order's own row: counted to it
orderRow, routeRow = list()
buyOne(orderRow)
check(orderRow.done and not routeRow.done, "the order's row is ticked")
local got = CraftwrightDB.ordersBought and CraftwrightDB.ordersBought["Friend-Forever"]
check(got and got[6338] == 1, "one rod counted to the order (got " .. tostring(got and got[6338]) .. ")")

print(fails == 0 and "unit_cw_order_bought_one_each OK" or ("unit_cw_order_bought_one_each: " .. fails .. " FAILED"))
