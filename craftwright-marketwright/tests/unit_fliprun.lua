-- Vendor flips bought one after another: a click on the heading, then the big button does the next one each press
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
-- the heading row
local head
for i = 1, 30 do
  local r = rawget(_G, "CraftwrightShop") and nil
end
for _, fr in ipairs(ALLFRAMES) do if fr.line and fr.line.flipHead then head = fr end end
check(head, "a heading row for the flips")
head:Click() Advance(0.1)
check(CW.S.flipRun, "clicking it starts buying them one after another")
local a = CW.Action()
print("  " .. tostring(a.label) .. " | " .. tostring(a.sub))
check(a.label == "Vendor flips: 1 of 2" and a.sub == "Check Green Sword is still listed", "the big button: the first (best) one")
AHCALLS = {}
a.run()
check(AHCALLS[1][1] == "search" and AHCALLS[1][2] == 102, "a press checks it")
MW.AH.Deliver("item", 102, { { price = 3000, qty = 1, buyout = 3000, auctionID = 11 } }, true)
Advance(0.1)
a = CW.Action()
check(a.label == "Buy 1 Green Sword for 30s", "then offers it (got " .. tostring(a.label) .. ")")
a.run()
check(AHCALLS[#AHCALLS][1] == "bid" and AHCALLS[#AHCALLS][2] == 11, "a press buys it")
FireEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 11) Advance(0.1)
a = CW.Action()
check(a.label == "Vendor flips: 2 of 2" and a.sub:find("Linen Cloth"), "on to the next (got " .. tostring(a.label) .. ")")
a.run()
MW.AH.Deliver("commodity", 101, { { price = 75, qty = 20 }, { price = 90, qty = 20 } }, true)
Advance(0.1)
check(AHCALLS[#AHCALLS][1] == "start" and AHCALLS[#AHCALLS][3] == 40, "its price asked for straight after the check")
FireEvent("COMMODITY_PRICE_UPDATED", 82.5, 3300) Advance(0.5)
FireEvent("COMMODITY_PURCHASE_SUCCEEDED") Advance(0.1)
a = CW.Action()
check(not CW.S.flipRun and not (a.label or ""):find("^Vendor flips"), "all bought: the run ends")
check(CW.S.msg.text == "Vendor flips: all done here." or CW.S.msg.text:find("^Bought"), "said so")
print(fails == 0 and "FLIP RUN OK" or ("FLIP RUN FAILS " .. fails))
