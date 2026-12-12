-- A guildmate's order ("For <name>" rows at the auction house) remembers what was bought for it (the owner, 11 Dec
-- 2026, question 18): only the rest shows, so mailing the materials away doesn't bring the rows back.
--   bought for the order, in the mail or bags: no row; mailed away: still no row
--   part bought: the rest shows, whether the part bought is still held or mailed
--   a purchase made from the route's own row is not counted to the order
--   /craft for clear forgets what was bought, so a new order starts whole
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[2840] = { name = "Copper Bar", icon = 1, stack = 20, sell = 2 }
ITEMS[2853] = { name = "Copper Bracers", icon = 5, stack = 1, sell = 20 }
RECIPES[2663] = { spell = 2663, name = "Copper Bracers", skill = "Blacksmithing", item = 2853, makes = 1, reagents = { 2840, 2 }, yellow = 50, grey = 60, rank = 1 }
MARKET[2840] = 100; MARKET[2853] = 1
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
CW.Replan() Advance(0.1)
CW.UI.Show() Advance(0.1)
CW.S.ctx.ah = true
MONEY = 10000000
local plan = CW.S.plan
CW.S.plan = nil   -- no route: only the orders
CW.S.books[2840] = { t = CW.Now(), list = { { price = 100, qty = 5000 } }, total = 5000, unit = 100, commodity = true }

local function rowFor(head, id)
  CW.S.ahList = nil
  for _, r in ipairs(CW.AHList().rows) do
    if r.kind == "buy" and r.id == id and r.head == head then return r end
  end
end
local function buyRow(row)
  local a = CW.AHRowAction(row)
  a.run()
  local q = AHCALLS[#AHCALLS]
  FireEvent("COMMODITY_PRICE_UPDATED", 100, 100 * q[3])
  Advance(0.5)
  if not (CW.S.quote and CW.S.quote.confirmed) then CW.ConfirmPurchase() end
  FireEvent("COMMODITY_PURCHASE_SUCCEEDED")
  Advance(0.1)
end

-- one order of 10 bars, bought in one go
CraftwrightDB.orders = { ["Friend-Forever"] = { [2663] = { item = 2853, crafts = 5, buys = { [2840] = 10 } } } }
local row = rowFor("For Friend", 2840)
check(row and row.n == 10, "set-up: For Friend, 10 bars (got " .. tostring(row and row.n) .. ")")
buyRow(row)
check(row.done, "the row is ticked")
AddItem(2840, 10)   -- out of the mailbox
check(rowFor("For Friend", 2840) == nil, "bought and held: no row")
RemoveItem(2840, 10)   -- mailed to the guildmate
CraftwrightDB.transit = nil   -- and the mailbox read since: nothing on its way
local back = rowFor("For Friend", 2840)
check(back == nil, "mailed away: the row does not come back (got " .. tostring(back and back.n) .. ")")
local o = CW.Profit.Orders()
check(#o == 1 and o[1].name == "Friend-Forever" and next(o[1].buys) == nil, "the order is still there, nothing left to buy")

-- more crafts added to the order: only the new part shows
CraftwrightDB.orders["Friend-Forever"][2663].buys[2840] = 16
row = rowFor("For Friend", 2840)
check(row and row.n == 6, "order raised to 16: 6 to buy (got " .. tostring(row and row.n) .. ")")

CraftwrightDB.transit = nil
-- part bought: the rest shows, held or mailed
CraftwrightDB.orders["Friend-Forever"] = nil   -- (its 6 would take spare bars first, by name)
CraftwrightDB.orders["Zed-Forever"] = { [2663] = { item = 2853, crafts = 5, buys = { [2840] = 10 } } }
CW.Profit.OrderBought("Zed-Forever", 2840, 4)
AddItem(2840, 4)
row = rowFor("For Zed", 2840)
check(row and row.n == 6, "4 of 10 bought and held: 6 to buy (got " .. tostring(row and row.n) .. ")")
RemoveItem(2840, 4)
row = rowFor("For Zed", 2840)
check(row and row.n == 6, "4 of 10 bought and mailed: still 6 (got " .. tostring(row and row.n) .. ")")
-- what you hold beyond what was bought still counts for the order, as before
AddItem(2840, 7)   -- the 4 bought and 3 more
row = rowFor("For Zed", 2840)
check(row and row.n == 3, "4 bought held and 3 spare: 3 to buy (got " .. tostring(row and row.n) .. ")")
RemoveItem(2840, 100000)

-- /craft for clear forgets what was bought
SlashCmdList.CRAFTWRIGHT("for clear")
check(CraftwrightDB.orders == nil or next(CraftwrightDB.orders) == nil, "cleared")
check(not (CraftwrightDB.ordersBought and next(CraftwrightDB.ordersBought)), "and what was bought for them")
CraftwrightDB.orders = { ["Friend-Forever"] = { [2663] = { item = 2853, crafts = 5, buys = { [2840] = 10 } } } }
row = rowFor("For Friend", 2840)
check(row and row.n == 10, "a new order starts whole (got " .. tostring(row and row.n) .. ")")
CraftwrightDB.orders = nil
CraftwrightDB.ordersBought = nil

-- with a route: a purchase from the route's own row is not the order's
CW.S.plan = plan
CW.Replan() Advance(0.1)
CW.S.books[2840] = { t = CW.Now(), list = { { price = 100, qty = 5000 } }, total = 5000, unit = 100, commodity = true }
CraftwrightDB.orders = { ["Friend-Forever"] = { [2663] = { item = 2853, crafts = 5, buys = { [2840] = 10 } } } }
CW.S.ahList = nil
local L = CW.AHList()
local orderRow, routeRow
for _, r in ipairs(L.rows) do
  if r.kind == "buy" and r.id == 2840 then
    if r.head == "For Friend" then orderRow = orderRow or r else routeRow = routeRow or r end
  end
end
check(orderRow and routeRow, "set-up: an order row and a route row for bars")
if orderRow and routeRow then
  buyRow(routeRow)
  check(routeRow.done and not orderRow.done, "the route's row is ticked, not the order's")
  check(not (CraftwrightDB.ordersBought and CraftwrightDB.ordersBought["Friend-Forever"]), "nothing counted to the order")
end

print(fails == 0 and "unit_cw_order_bought OK" or ("unit_cw_order_bought: " .. fails .. " FAILED"))
