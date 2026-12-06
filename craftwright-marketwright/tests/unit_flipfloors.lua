-- Two minimums, typed in: stacks by the whole buy (one click), gear by each one (a click and a bag slot each). Either
-- can be off. Gear starts at 10s; flips that were off stay off.
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[103] = { name = "Iron Bar", icon = 7, stack = 20, sell = 200 }
ITEMS[107] = { name = "Hefty Battlehammer", icon = 7, stack = 1, sell = 900 }
ITEMS[109] = { name = "Polished Zweihander", icon = 7, stack = 1, sell = 3000 }
C_AuctionHouse = C_AuctionHouse or {}
C_AuctionHouse.GetItemKeyInfo = function(key) return { isCommodity = (ITEMS[key.itemID] and ITEMS[key.itemID].stack or 1) > 1 } end
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
CraftwrightDB.autoRefresh = false
FireEvent("PLAYER_LOGIN")
Advance(0.1)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local MW, DB = Marketwright, CraftwrightDB
check(DB.flipMin == 100 and DB.flipMinGear == 1000, "stacks 1s, gear 10s each, to start")
-- typed money
local P = CW.ParseMoney
check(P("2s") == 200 and P("50c") == 50 and P("1g 5s 3c") == 10503 and P(" 12S 50C ") == 1250, "money typed")
check(P("off") == false and P("") == false and P("0") == false and P("0s") == false, "off")
check(P("lots") == nil and P("5") == nil and P("2s x") == nil and P("g") == nil, "not money: nil")
-- the list: 30 bars 50c under (+15s, one click), hammers 3s under each, a zweihander 15s under
local m = MW.I.Market()
local T0 = GetServerTime() - 600
local lines = { "key,count,buyout,minBid,timeLeft,owner", "103,30,4500,0,4," }
for _ = 1, 4 do lines[#lines + 1] = "107,1,600,0,4," end
lines[#lines + 1] = "109,1,1500,0,4,"
m.prev = { t = T0, enc = "csv", veryLong = 4, data = table.concat(lines, "\n") }
m.items = "103,150,30,150\n107,600,4,600\n109,1500,1,1500"
m.scanAt, m.auctions, m.itemCount = T0, 6, 3
MW.I.ResetItems()
for id in pairs(ITEMS) do CW.SellPrice(id) end
MW.AH.Sweep = function() return false end
MW.AH.Sweeping = function() return nil end
MW.AH.LastSweep = function() return nil end
FireEvent("AUCTION_HOUSE_SHOW") Advance(0.5)
local function rows()
  local by = {}
  for _ = 1, 10 do Advance(0.1) end
  for _, r in ipairs(CW.FlipRows()) do by[r.id] = r end
  for _ = 1, 10 do Advance(0.1) end
  by = {}
  for _, r in ipairs(CW.FlipRows()) do by[r.id] = r end
  return by
end
local by = rows()
check(by[103] and by[103].profit == 1500, "bars: +15s in one click")
check(by[109] and by[109].profit == 1500, "the zweihander: 15s, over gear's 10s")
check(not by[107], "hammers 3s each: under gear's 10s")
-- gear lower: the hammers come in
DB.flipMinGear = 300
by = rows()
check(by[107] and by[107].n == 4, "gear at 3s: the hammers")
-- stacks off, gear on
DB.flipMin = false
by = rows()
check(not by[103] and by[109] and CW.FlipsOn(), "stacks off: no bars, gear still")
-- gear off, stacks on
DB.flipMin, DB.flipMinGear = 100, false
by = rows()
check(by[103] and not by[107] and not by[109], "gear off: only the bars")
check(CW.FlipFloorText() == "stacks 1s, gear off", "in words (got " .. CW.FlipFloorText() .. ")")
-- both off
DB.flipMin = false
check(not CW.FlipsOn() and #CW.FlipRows() == 0, "both off: none")
print(fails == 0 and "FLIP FLOORS OK" or ("FLIP FLOORS FAILS " .. fails))
