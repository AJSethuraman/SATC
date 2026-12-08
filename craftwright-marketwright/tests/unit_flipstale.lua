-- A vendor price the game has changed: read again each session, never the first one kept for good. On 7 Dec 2026
-- Forever cut Bottled Screams and its family from 2g 50s to 50s; the saved 2g 50s stayed, vendor flips said +948g on
-- Bottled Screams at 99s 85c each, and the owner bought and lost money ("dude i lost like 50 gold").
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[273131] = { name = "Bottled Screams", icon = 1, stack = 20, sell = 5000 }    -- the game says 50s now
-- 273125: the game hasn't loaded it this session (no vendor price from it yet)
ITEMS[101] = { name = "Linen Cloth", icon = 8, stack = 20, sell = 100 }
local asked = {}
C_Item.RequestLoadItemDataByID = function(id) asked[#asked + 1] = id end
-- a save from before: 2g 50s kept for both, in Craftwright and Marketwright
CraftwrightDB = { sellPrices = { [273131] = 25000, [273125] = 25000, [101] = 100 } }
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
CraftwrightDB.autoRefresh = false
FireEvent("PLAYER_LOGIN")
local FL = Marketwright.Flips
FL.DB().on = true
Advance(0.1)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
FL.DB().sellPrices = FL.DB().sellPrices or {}
FL.DB().sellPrices[273131], FL.DB().sellPrices[273125] = 25000, 25000
FL.DB().stackSizes = FL.DB().stackSizes or {}
FL.DB().stackSizes[273125] = 20   -- remembered too, as a real save has it

-- the game's figure wins, and replaces the saved one
check(FL.SellPrice(273131) == 5000 and FL.DB().sellPrices[273131] == 5000, "Bottled Screams: the game's 50s, not the saved 2g 50s (got " .. tostring(FL.SellPrice(273131)) .. ")")
check(CW.SellPrice(273131) == 5000, "Craftwright says 50s too (got " .. tostring(CW.SellPrice(273131)) .. ")")
check(FL.SellFresh(273131) and not FL.SellFresh(273125), "read this session: one yes, the unloaded one no")

-- the scan: Bottled Screams at 99s 85c, Lich's Index Finger at 1g, linen under its 1s
local MW = Marketwright
local m = MW.I.Market()
local T0 = GetServerTime() - 600
m.prev = { t = T0, enc = "csv", veryLong = 4, data = "key,count,buyout,minBid,timeLeft,owner\n"
  .. "273131,20,199700,0,4,\n273125,20,200000,0,4,\n101,20,1500,0,4," }
m.items = "273131,9985,20,9985\n273125,10000,20,10000\n101,75,20,75"
m.scanAt, m.auctions, m.itemCount = T0, 3, 3
MW.I.ResetItems()
local got
FL.FindFlips(function(fl) got = fl end)
Advance(0.3)
local by = {}
for _, r in ipairs(got and got.rows or {}) do by[r.id] = r end
check(not by[273131], "Bottled Screams at 99s 85c is no flip at 50s")
check(not by[273125], "an unloaded item's remembered 2g 50s isn't a flip until the game says so")
check(by[101], "linen still is")
local wanted = false
for _, id in ipairs(asked) do if id == 273125 then wanted = true end end
check(wanted, "and the game is asked for its price")

-- the check before buying: the remembered price buys nothing
local row = { kind = "flip", id = 273125, sell = 25000, low = 10000 }
FL.FlipLive(row, "commodity", { { price = 10000, qty = 40 } })
check(row.n == 0 and row.sell == 0, "the check before buying won't buy on a remembered price (got " .. tostring(row.n) .. ")")
-- the game answers 50s: still nothing to buy at 1g
ITEMS[273125] = { name = "Lich's Index Finger", icon = 1, stack = 20, sell = 5000 }
FireEvent("GET_ITEM_INFO_RECEIVED", 273125, true)
Advance(1)
check(FL.SellPrice(273125) == 5000, "the game's 50s once it answers (got " .. tostring(FL.SellPrice(273125)) .. ")")
FL.FlipLive(row, "commodity", { { price = 10000, qty = 40 } })
check(row.n == 0, "and 1g each is still no flip")

-- a vendor that pays less than the game says: believed, for that item, and the sale counted at what it paid
ITEMS[273131].sell = 25000                        -- the game still says 2g 50s, the vendor pays 50s
FL.DB().sellPrices[273131] = 25000
FL.FlipNoteBuy(273131, 40, 399400)   -- bought as a flip
AddItem(273131, 20) AddItem(273131, 20)
FireEvent("MERCHANT_SHOW")
Advance(0.1)
PRINTS = {}
-- the gold first, the bags after, as the game may send them: judged together once both are still
MONEY = MONEY + 40 * 5000
FL.FlipWatch()
for b = 0, 4 do for s = 1, BAGSIZE do local e = BAGS[b][s] if e and e.itemID == 273131 then C_Container.UseContainerItem(b, s) end end end
FL.FlipWatch()
Advance(2)
check(FL.DB().vendorPaid and FL.DB().vendorPaid[273131] == 5000, "the vendor's 50s is kept (got " .. tostring(FL.DB().vendorPaid and FL.DB().vendorPaid[273131]) .. ")")
check(FL.SellPrice(273131) == 5000, "and used, whatever the game says")
local said = table.concat(PRINTS, "\n")
check(said:find("Bottled Screams: the vendor paid 50s each, not 2g 50s. Flips use 50s now.", 1, true), "said so (got " .. said .. ")")
FireEvent("MERCHANT_CLOSED")

-- Never suggested when the market says the vendor price is wrong. On 7 Dec 2026 1,433 Bottled Screams were listed at
-- 99s 85c and up, usually 1g 21s, against 2g 50s: if a vendor paid that, nobody would list under it. The owner: "the
-- problem is the sale sure but it's also the fact that it was ever suggested".
ITEMS[273129] = { name = "Essence of Anarchy", icon = 1, stack = 20, sell = 25000 }   -- the game's table says 2g 50s
ITEMS[102] = { name = "Wool Cloth", icon = 8, stack = 20, sell = 100 }
FL.SellPrice(273129) FL.SellPrice(102)
local function scan(t)
  m.prev = { t = t, enc = "csv", veryLong = 4, data = "key,count,buyout,minBid,timeLeft,owner\n"
    .. "273129,20,199700,0,4,\n102,20,1500,0,4," }
  m.items = "273129,9985,20,9985\n102,75,20,75"
  m.scanAt, m.auctions, m.itemCount = t, 2, 2
  MW.I.ResetItems()
  local r
  FL.FindFlips(function(fl) r = fl end)
  Advance(0.3)
  local by = {}
  for _, x in ipairs(r and r.rows or {}) do by[x.id] = x end
  return by, r
end
local forge = nil
local realForge = MW.ForgeItems
MW.ForgeItems = function() return forge end
by = scan(T0 + 1)
check(by[273129], "control: with nothing from the Forge, the game's 2g 50s at 99s 85c reads as a flip")
forge = { [273129] = { usual = 12100, sold = 40 }, [102] = { usual = 150, sold = 5 } }
local fl
by, fl = scan(T0 + 2)
check(not by[273129], "the Forge says it usually sells for 1g 21s: not a flip at a said 2g 50s")
check(by[102], "wool, usually 1s 50c against a vendor's 1s, still is")
check(fl and fl.doubted == 1, "counted as left out (got " .. tostring(fl and fl.doubted) .. ")")
row = { kind = "flip", id = 273129, sell = 25000, low = 9985 }
FL.FlipLive(row, "commodity", { { price = 9985, qty = 40 } })
check(row.n == 0, "and the check before buying buys none (got " .. tostring(row.n) .. ")")
forge = { [273129] = { usual = 24000, sold = 40 } }
check(FL.Doubt(273129, 25000) == nil, "a few percent under, as real flips are: no doubt")
forge = { [273129] = { usual = 12100, sold = 0 } }
check(FL.Doubt(273129, 25000) == nil, "no sales seen: the Forge's usual isn't evidence")
forge = nil

-- A burst at a vendor: Essence of Anarchy sold with a pile of junk, the junk's gold covering for it. Until 7 Dec 2026
-- only the flips were counted, so the junk's gold hid a vendor paying a fifth of what was said.
ITEMS[90] = { name = "Broken Fang", icon = 1, stack = 20, sell = 2000 }
FL.FlipNoteBuy(273129, 20, 199700)
AddItem(273129, 20)
for i = 1, 10 do AddItem(90, 20) end
local lifeGot = FL.FlipBook().life.got
FireEvent("MERCHANT_SHOW")
Advance(0.1)
PRINTS = {}
for b = 0, 4 do for s = 1, BAGSIZE do local e = BAGS[b][s] if e and (e.itemID == 273129 or e.itemID == 90) then C_Container.UseContainerItem(b, s) end end end
MONEY = MONEY + 20 * 5000 + 200 * 2000            -- the vendor pays 50s for the Essence, the fangs in full
FL.FlipWatch()
Advance(2)
check(FL.Doubt(273129, 25000) == "vendor", "the short burst puts the Essence in doubt (got " .. tostring(FL.Doubt(273129, 25000)) .. ")")
check(FL.Doubt(90, 2000) == nil, "the fangs, never a flip, aren't")
said = table.concat(PRINTS, "\n")
check(said:find("Not flips until they sell in full: Essence of Anarchy.", 1, true), "said so (got " .. said .. ")")
local booked = FL.FlipBook().life.got - lifeGot
local share = (20 * 5000 + 200 * 2000) / (20 * 25000 + 200 * 2000)
check(math.abs(booked - math.floor(20 * 25000 * share + 0.5)) <= 1, "booked at the gold that came in, not the 5g said (got " .. booked .. ")")
check(booked < 20 * 25000, "never the said 5g")
FireEvent("MERCHANT_CLOSED")
by = scan(T0 + 3)
check(not by[273129], "in doubt: not suggested, with no word from the Forge")
row = { kind = "flip", id = 273129, sell = 25000, low = 9985 }
FL.FlipLive(row, "commodity", { { price = 9985, qty = 40 } })
check(row.n == 0, "and not bought")
-- the same burst paid in full clears it
AddItem(273129, 20) AddItem(90, 20)
FireEvent("MERCHANT_SHOW")
Advance(0.1)
for b = 0, 4 do for s = 1, BAGSIZE do local e = BAGS[b][s] if e and (e.itemID == 273129 or e.itemID == 90) then C_Container.UseContainerItem(b, s) end end end
MONEY = MONEY + 20 * 25000 + 20 * 2000
FL.FlipWatch()
FireEvent("MERCHANT_CLOSED")
check(FL.Doubt(273129, 25000) == nil, "a sale with it in, paid in full, clears it (got " .. tostring(FL.Doubt(273129, 25000)) .. ")")
-- a week on, the doubt lapses and only the market check stands
FL.DB().vendorDoubt[273129] = GetServerTime() - 8 * 86400
check(FL.Doubt(273129, 25000) == nil, "a week-old doubt lapses")
MW.ForgeItems = realForge

print(fails == 0 and "FLIPSTALE OK" or ("FLIPSTALE FAILS " .. fails))
