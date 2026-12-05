-- What vendor flips made: bought, then sold to a vendor (Craftwright's button, or by hand), this session and in all
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[101] = { name = "Linen Cloth", icon = 8, stack = 20, sell = 100 }
ITEMS[102] = { name = "Green Sword", icon = 7, stack = 1, sell = 5000 }
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
CraftwrightDB.autoRefresh = false
FireEvent("PLAYER_LOGIN")
Advance(0.1)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local MW = Marketwright
local m = MW.I.Market()
local T0 = GetServerTime() - 600
m.prev = { t = T0, enc = "csv", veryLong = 4, data = "key,count,buyout,minBid,timeLeft,owner\n"
  .. "101,20,1500,0,4,\n101,20,1800,0,4,\n102,1,3000,0,4," }
m.items = "101,75,40,90\n102,3000,1,3000"
m.scanAt, m.auctions, m.itemCount = T0, 3, 2
MW.I.ResetItems()
CW.UI.Show() Advance(0.1)
FireEvent("AUCTION_HOUSE_SHOW") Advance(1.5)
CW.UI.Render() Advance(0.1)
local by = {}
for _, r in ipairs(CW.S.flips.rows) do by[r.id] = r end
-- buy 40 linen for 33s and the sword for 30s
CW.AHDo(by[101])
MW.AH.Deliver("commodity", 101, { { price = 75, qty = 20 }, { price = 90, qty = 20 } }, true)
Advance(0.1)
FireEvent("COMMODITY_PRICE_UPDATED", 82.5, 3300) Advance(0.5)
FireEvent("COMMODITY_PURCHASE_SUCCEEDED") Advance(0.1)
CW.AHDo(by[102])
MW.AH.Deliver("item", 102, { { price = 3000, qty = 1, buyout = 3000, auctionID = 11 } }, true)
Advance(0.1)
CW.AHDo(by[102])
FireEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 11) Advance(0.1)
local life = CraftwrightDB.flipBook.life
check(life.bought == 41 and life.paid == 6300, "bought: 41 for 63s (got " .. life.bought .. ", " .. life.paid .. ")")
FireEvent("AUCTION_HOUSE_CLOSED") Advance(0.1)
-- they come by mail; 20 linen of your own besides
AddItem(101, 60) AddItem(102, 1)
-- at a vendor: one click sells the flips, not your own linen
local use = C_Container.UseContainerItem
C_Container.UseContainerItem = function(b, s)
  local e = BAGS[b][s]
  if e and CW.S.ctx.merchant then MONEY = MONEY + ITEMS[e.itemID].sell * e.stackCount end
  use(b, s)
  C_Timer.After(0.05, function() FireEvent("BAG_UPDATE_DELAYED") end)
end
FireEvent("MERCHANT_SHOW") Advance(0.1)
local a = CW.Action()
print("  " .. tostring(a.label) .. " | " .. tostring(a.sub))
check(a.label == "Sell 41 vendor flips" and a.sub == "For 90s: +27s over what they cost", "the button: sell them (got " .. tostring(a.label) .. ")")
PRINTS = {}
a.run()
Advance(2)
check(CountBags(101) == 20 and CountBags(102) == 0, "the flips sold, your own 20 linen kept (linen left " .. CountBags(101) .. ")")
check(life.sold == 41 and life.got == 9000 and math.abs(CW.FlipMade(life) - 2700) < 0.01, "counted: 41 sold for 90s, +27s")
FireEvent("MERCHANT_CLOSED") Advance(0.1)
local said = table.concat(PRINTS, "\n")
print(said)
check(said:find("vendor flips: sold 41 for 90s, %+27s over what they cost. This session %+27s, in all %+27s."), "said once the vendor closed")
-- by hand: bought one more sword, sold with a right-click: counted too
CW.FlipNoteBuy(102, 1, 2000)
AddItem(102, 1)
FireEvent("MERCHANT_SHOW") Advance(0.1)
for bag = 0, 4 do for sl = 1, BAGSIZE do local e = BAGS[bag][sl] if e and e.itemID == 102 then C_Container.UseContainerItem(bag, sl) end end end
Advance(0.5)
check(life.sold == 42 and math.abs(CW.FlipMade(life) - 5700) < 0.01, "a sale by hand counted: +30s more (made " .. CW.FlipMade(life) .. ")")
FireEvent("MERCHANT_CLOSED") Advance(0.1)
-- /cw flips says what they've made
PRINTS = {}
SlashCmdList.CRAFTWRIGHT("flips") Advance(0.1)
said = table.concat(PRINTS, "\n")
check(said:find("vendor flips made this session %+57s %(42 sold%); in all %+57s %(42 sold for 1g 40s%)"), "/cw flips: what they made (got " .. said:sub(1, 200) .. ")")
-- a new session: the session starts again, all of it stays
check(CW.FlipMade(CW.S.flipSession) == 5700, "this session")
print(fails == 0 and "FLIPBOOK OK" or ("FLIPBOOK FAILS " .. fails))
