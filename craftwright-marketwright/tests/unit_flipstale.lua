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
for b = 0, 4 do for s = 1, BAGSIZE do local e = BAGS[b][s] if e and e.itemID == 273131 then C_Container.UseContainerItem(b, s) end end end
MONEY = MONEY + 40 * 5000
FL.FlipWatch()
check(FL.DB().vendorPaid and FL.DB().vendorPaid[273131] == 5000, "the vendor's 50s is kept (got " .. tostring(FL.DB().vendorPaid and FL.DB().vendorPaid[273131]) .. ")")
check(FL.SellPrice(273131) == 5000, "and used, whatever the game says")
local said = table.concat(PRINTS, "\n")
check(said:find("Bottled Screams: the vendor paid 50s each, not 2g 50s. Flips use 50s now.", 1, true), "said so (got " .. said .. ")")
FireEvent("MERCHANT_CLOSED")

print(fails == 0 and "FLIPSTALE OK" or ("FLIPSTALE FAILS " .. fails))
