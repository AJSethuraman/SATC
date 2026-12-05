dofile(TEST_ROOT .. "/stubs.lua")
-- Two ways from 1 to 20: Copper Bracers (2 bars, 200c a craft) and a linen piece (4 cloth, 400c a craft).
ITEMS[2840] = { name = "Copper Bar", icon = 1, stack = 20, sell = 2 }
ITEMS[2589] = { name = "Linen Cloth", icon = 8, stack = 20, sell = 1 }
ITEMS[2853] = { name = "Copper Bracers", icon = 5, stack = 1, sell = 20 }
ITEMS[9002] = { name = "Linen Piece", icon = 5, stack = 1, sell = 20 }
RECIPES[2663] = { spell = 2663, name = "Copper Bracers", skill = "Blacksmithing", item = 2853, makes = 1, reagents = { 2840, 2 }, yellow = 30, grey = 60, rank = 1 }
RECIPES[9001] = { spell = 9001, name = "Linen Piece", skill = "Blacksmithing", item = 9002, makes = 1, reagents = { 2589, 4 }, yellow = 30, grey = 60, rank = 1 }
MARKET[2840] = 100; MARKET[2589] = 100
KNOWN[2663] = true; KNOWN[9001] = true
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
FireEvent("PLAYER_LOGIN")
CraftwrightDB.resale = "keep"
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local function run(owned)
  return CW.Build("Blacksmithing", 1, 20, { known = { [2663] = true, [9001] = true }, learn = false, sell = true, owned = owned })
end
local function show(tag, p)
  local t = {}
  for _, st in ipairs(p.steps) do t[#t + 1] = ("%d-%d %s"):format(st.from, st.to, RECIPES[st.spell].name) end
  print("  " .. tag .. ": " .. table.concat(t, ", ") .. "  cost " .. math.floor(p.cost + 0.5))
end
local function stepOf(p, spell)
  for _, st in ipairs(p.steps) do if st.spell == spell then return st end end
end

-- no limit known: bracers all the way
local p = run()
show("no limit", p)
check(#p.steps == 1 and p.steps[1].spell == 2663, "bracers all the way when nothing limits them")

-- our search saw 10 bars listed: bracers for 5 points, then the linen piece
CW.S.books[2840] = { t = CW.Now(), list = { { price = 100, qty = 10 } }, total = 10, unit = 100 }
p = run()
show("10 bars listed", p)
local b, l = stepOf(p, 2663), stepOf(p, 9001)
check(b and b.from == 1 and b.to == 6, "bracers while the 10 bars last (got " .. tostring(b and b.to) .. ")")
check(l and l.from == 6 and l.to == 20, "then the linen piece")
check(p.reached == 20, "reaches 20")

-- 10 at 100, then 100 more at 500: past the cheap ones bracers cost 1000 a craft, the linen piece 400
CW.S.books[2840] = { t = CW.Now(), list = { { price = 100, qty = 10 }, { price = 500, qty = 100 } }, total = 110, unit = 100 }
p = run()
show("10 cheap, then dear", p)
b = stepOf(p, 2663)
check(b and b.to == 6, "the dearer listings lose to the linen piece (got " .. tostring(b and b.to) .. ")")

-- 6 more bars in your bags: those first, then the 10 listed
CW.S.books[2840] = { t = CW.Now(), list = { { price = 100, qty = 10 } }, total = 10, unit = 100 }
p = run({ [2840] = 6 })
show("6 held + 10 listed", p)
b = stepOf(p, 2663)
check(b and b.to == 9, "held bars plus listed ones: 8 points of bracers (got " .. tostring(b and b.to) .. ")")

-- no search, but the latest scan saw 6 listed
CW.S.books = {}
local MW = Marketwright
local item = MW.Item
MW.Item = function(id) if id == 2840 then return 100, 6, 100, CW.Now() - 60 end return item(id) end
p = run()
show("scan saw 6", p)
b = stepOf(p, 2663)
check(b and b.to == 4, "the scan's 6 bars: 3 points of bracers (got " .. tostring(b and b.to) .. ")")
MW.Item = item

-- linen limited too: whatever's left after both runs out is still planned, as unpriced
CW.S.books[2840] = { t = CW.Now(), list = { { price = 100, qty = 10 } }, total = 10, unit = 100 }
CW.S.books[2589] = { t = CW.Now(), list = { { price = 100, qty = 8 } }, total = 8, unit = 100 }
p = run()
show("both short", p)
check(p.reached == 20 and p.unpricedSteps > 0, "the rest shows as short, not a dead end")
print(fails == 0 and "SUPPLY OK" or (fails .. " SUPPLY FAILURES"))
