-- Your share of a market: the planner, the listing and the money list count your slice of a day's sales
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[2840] = { name = "Copper Bar", icon = 1, stack = 20, sell = 2 }
ITEMS[2853] = { name = "Copper Bracers", icon = 5, stack = 1, sell = 20 }
RECIPES[2663] = { spell = 2663, name = "Copper Bracers", skill = "Blacksmithing", item = 2853, makes = 1, reagents = { 2840, 2 }, yellow = 20, grey = 60, rank = 1 }
MARKET[2840] = 100; MARKET[2853] = 5000
KNOWN[2663] = true
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
FireEvent("PLAYER_LOGIN")
Advance(0.1)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local MW = Marketwright
local NEAR = 3
MW.SoldPerDay = function(id) if id == 2853 then return 20, 10 end return nil end
MW.Item = function(id)
  if id == 2853 then return 5000, 30, 5000, CW.Now() - 60, NEAR end
  if id == 2840 then return 90, 500, 100, CW.Now() - 60 end
  return nil, 0
end
-- 3 others near the lowest: a quarter of the 20 a day
local share, near = CW.Share(2853)
check(share == 0.25 and near == 3, "1 in 4")
check(CW.MyDemand(2853) == 5, "5 of yours a day")
-- who sells unknown: the default quarter
check(CW.Share(2840) == CW.DEFAULT_SHARE, "unknown: the default share")
-- listing: your day's sales, 5
CraftwrightDB.resale = "ah" CraftwrightDB.minListed = 0
CraftwrightDB.made[CW.Char()] = { [2853] = 20 }
AddItem(2853, 20)
check(CW.KeepForAH(2853) == 5, "keeps your 5 for the AH (got " .. tostring(CW.KeepForAH(2853)) .. ")")
-- the money list: your slice for a day's worth and for how many a click makes
-- your other characters as Hammerprice last read them: Marketwright still reads that record while it's installed
Hammerprice = Hammerprice or { Inventory = {} }
Hammerprice.Inventory.Characters = function() return { { guid = "Player-1", name = "Jesus Macy-Forever", rec = { crafting = { professions = { Blacksmithing = { rank = 60 } }, known = { [2663] = true } } } } } end
RemoveItem(2853, 20)
local rows = CW.Profit.Find("me")
local r = rows[1]
check(r and r.item == 2853 and r.slice == 5, "slice 5 a day")
check(r and math.abs(r.day - r.profit * 5) < 0.01, "a day's worth: profit times your 5")
check(r and CW.Profit.MakeCount(r) == 5, "a click makes 5 (got " .. tostring(r and CW.Profit.MakeCount(r)) .. ")")
-- alone at the lowest: all of it
NEAR = 0
rows = CW.Profit.Find("me")
check(rows[1] and rows[1].slice == 20, "nobody else near the lowest: all 20")
-- guild scope counts the guild bank
NEAR = 3
MW.Inventory.GuildBank = function() return { [2840] = 40 } end
rows = CW.Profit.Find("guild")
check(rows[1] and rows[1].have == 20 and rows[1].fromGuild, "40 bars in the guild bank: 20 bracers (got " .. tostring(rows[1] and rows[1].have) .. ")")
rows = CW.Profit.Find("me")
check(rows[1] and rows[1].have == 0, "just you: not the guild bank's")
-- set by hand: half, whoever else sells
CraftwrightDB.marketShare = 0.5
check(CW.Share(2853) == 0.5 and CW.MyDemand(2853) == 10, "set to half: 10 of the 20")
rows = CW.Profit.Find("me")
check(rows[1] and rows[1].slice == 10 and rows[1].shareSet, "the money list too")
-- the settings row: Auto, 1/4, 1/2, All; clicking All sets it
CraftwrightDB.resale = "ah"
CW.UI.Show()
CW.UI.ShowOpts()
local allBtn
for _, f in ipairs(ALLFRAMES) do if rawget(f, "share") == 1 then allBtn = f end end
check(allBtn, "an All button")
if allBtn then allBtn:Click() end
check(CraftwrightDB.marketShare == 1 and CW.MyDemand(2853) == 20, "All: every sale counts")
local autoBtn
for _, f in ipairs(ALLFRAMES) do if rawget(f, "share") == false then autoBtn = f end end
if autoBtn then autoBtn:Click() end
check(CraftwrightDB.marketShare == nil and CW.Share(2853) == 0.25, "Auto: worked out again")
for _, fs in ipairs(FONTSTRINGS) do
  if fs:IsVisible() and fs.text and fs.text ~= "" and fs.boxW and fs:GetUnboundedStringWidth() > fs.boxW + 0.5 then
    fails = fails + 1 print(("OVERFLOW %q %.0f > %d"):format(fs.text, fs:GetUnboundedStringWidth(), fs.boxW))
  end
end
-- learned from your own sales: 20 sold over the last 5 days, of a market selling 10 a day there
CraftwrightDB.marketShare = nil
local today = MW.Today()
local realSales, realPer, realItem = MW.Inventory.Sales, MW.SoldPerDay, MW.Item
MW.Inventory.Sales = function(from, to, all)
  local out = {}
  for k = 0, 4 do out[#out + 1] = { t = (today - k) * 86400 + 43200, id = 4242, name = "Learned Thing", n = 4, net = 100 } end
  return out
end
MW.SoldPerDay = function(id) if id == 4242 then return 10, 48 end return realPer(id) end
MW.Item = function(id) if id == 4242 then return 100, 20, 110, CW.Now() - 60 end return realItem(id) end
ITEMS[4242] = { name = "Learned Thing", icon = 1, stack = 20, sell = 1 }
local share, near, set, mine, market = CW.Share(4242)
local want = (20 + CW.SHARE_WEIGHT * CW.DEFAULT_SHARE) / (50 + CW.SHARE_WEIGHT)
check(math.abs(share - want) < 1e-9 and mine == 20 and market == 50, "your share from your sales: (20 + 10 x 1/4) / (50 + 10) (got " .. tostring(share) .. ")")
-- none sold: the starting guess
MW.Inventory.Sales = function() return {} end
check(CW.Share(4242) == CW.DEFAULT_SHARE, "none sold: a quarter")
-- set by hand: that, whatever you sold
CraftwrightDB.marketShare = 0.5
check(CW.Share(4242) == 0.5, "set by hand wins")
CraftwrightDB.marketShare = nil
MW.Inventory.Sales, MW.SoldPerDay, MW.Item = realSales, realPer, realItem
print(fails == 0 and "SHARE OK" or ("SHARE FAILS " .. fails))
