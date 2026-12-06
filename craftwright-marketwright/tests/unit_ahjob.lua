-- At the auction house: a job (making to sell) stopped or started while you're there changes the list; a sell-back
-- row says "to list", not "?"
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[2840] = { name = "Copper Bar", icon = 1, stack = 20, sell = 2 }
ITEMS[2853] = { name = "Copper Bracers", icon = 5, stack = 1, sell = 20 }
ITEMS[2589] = { name = "Linen Cloth", icon = 8, stack = 20, sell = 1 }
RECIPES[2663] = { spell = 2663, name = "Copper Bracers", skill = "Blacksmithing", item = 2853, makes = 1, reagents = { 2840, 2 }, yellow = 20, grey = 60, rank = 1 }
MARKET[2840] = 100; MARKET[2853] = 5000
KNOWN[2663] = true
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
CraftwrightDB.autoRefresh = false
CraftwrightDB.flipMin, CraftwrightDB.flipMinGear = false, false
CraftwrightDB.target = { Blacksmithing = 1 }
FireEvent("PLAYER_LOGIN")
Advance(0.1)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
-- linen bought for a route that's gone: to sell back
AddItem(2589, 40)
CW.Paid()[2589] = 40
PRICEDB[2589] = { b = 60, q = 300, t = SERVER - 600, v = 60 }
CraftwrightDB.resale = "vendor"
CW.StartJob({ spell = 2663, item = 2853, mats = { { id = 2840, n = 2, from = "ah" } } }, 5)
Advance(0.1)
check(CW.S.plan and CW.S.plan.job, "making 5 bracers to sell")
CW.UI.Show()
FireEvent("AUCTION_HOUSE_SHOW") Advance(1.5)
local function kinds()
  local k = {}
  for _, r in ipairs(CW.AHList() and CW.AHList().rows or {}) do k[#k + 1] = r.kind .. ":" .. r.id end
  return table.concat(k, " ")
end
print("  with the job: " .. kinds())
check(kinds():find("buy:2840") and kinds():find("sell:2589"), "the job's bars to buy, the linen to sell back")
check((CW.Action().label or ""):find("^Buy"), "the big button buys the bars")
-- the sell-back row's last column
CW.UI.Render()
local sf = _G.CraftwrightShop
local cells = {}
for _, fs in ipairs(FONTSTRINGS) do
  local o, inside = fs, false
  while o do if o == sf then inside = true break end o = rawget(o, "parent") end
  if inside and fs:IsVisible() then cells[#cells + 1] = tostring(fs.text) end
end
local all = table.concat(cells, " | ")
check(not all:find("| %? |") and not all:find("| %?$"), "no \"?\" on a sell-back row (got " .. all .. ")")
check(all:find("Linen Cloth | 40 | to list"), "it says to list")
-- stopped at the auction house: its rows go
CW.StopJob() Advance(0.1)
print("  job stopped: " .. kinds())
check(not kinds():find("buy:2840"), "the stopped job's bars are off the list")
check(kinds():find("sell:2589"), "the linen still to sell back")
local a = CW.Action()
check(not (a.label or ""):find("^Buy"), "the big button doesn't buy for a stopped job (got " .. tostring(a.label) .. ")")
CW.UI.Render()
for _, fs in ipairs(FONTSTRINGS) do
  if fs:IsVisible() and tostring(fs.text):find("^To sell: Copper Bracers") then check(false, "the job's heading is gone") end
end
-- started again while there: its rows come back
CW.StartJob({ spell = 2663, item = 2853, mats = { { id = 2840, n = 2, from = "ah" } } }, 5)
Advance(0.1)
check(kinds():find("buy:2840"), "a job started at the auction house: its bars on the list")
print(fails == 0 and "AHJOB OK" or ("AHJOB FAILS " .. fails))
