-- Items vendors won't buy, whatever the game's data says (Blinding Powder: 1s 25c in the data, "The merchant doesn't
-- want that item" at the vendor): never a vendor flip, and anything a vendor refuses drops off for good.
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[5530] = { name = "Blinding Powder", icon = 1, stack = 20, sell = 125 }
ITEMS[101] = { name = "Linen Cloth", icon = 8, stack = 20, sell = 100 }
ITEMS[108] = { name = "Odd Thing", icon = 7, stack = 20, sell = 1000 }
ITEMS[109] = { name = "Other Thing", icon = 7, stack = 20, sell = 1000 }
-- the game's hook: runs after the call
function hooksecurefunc(t, name, f)
  local orig = t[name]
  t[name] = function(...) local r = { orig(...) } f(...) return unpack(r) end
end
ERR_VENDOR_DOESNT_BUY = "The merchant doesn't want that item."
-- vendors refuse Odd Thing and Other Thing: they stay in the bag (in the game a sold item is still there a moment
-- after too, so the hook sees whatever was used)
local REFUSE = { [108] = true, [109] = true }
local use = C_Container.UseContainerItem
C_Container.UseContainerItem = function(b, s) if BAGS[b][s] and REFUSE[BAGS[b][s].itemID] then return end return use(b, s) end
-- a save from before: the data's 1s 25c kept for Blinding Powder
CraftwrightDB = { sellPrices = { [5530] = 125, [101] = 100 } }
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
CraftwrightDB.autoRefresh = false
FireEvent("PLAYER_LOGIN")
local FL = Marketwright.Flips
FL.DB().on = true   -- vendor flips: off until turned on
Advance(0.1)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local DB = CraftwrightDB
check(DB.sellPrices[5530] == 0, "the old saved 1s 25c: nothing now (got " .. tostring(DB.sellPrices[5530]) .. ")")
check(DB.sellPrices[101] == 100, "Linen Cloth keeps its price")
DB.sellPrices[5530] = nil
check(FL.SellPrice(5530) == 0, "asked again: nothing, whatever the data says")
check(FL.SellPrice(108) == 1000, "an item never refused: the data's price")

-- listed far under the data's price: not a flip
local MW = Marketwright
local m = MW.I.Market()
local T0 = GetServerTime() - 600
m.prev = { t = T0, enc = "csv", data = "key,count,buyout,minBid,timeLeft,owner\n"
  .. table.concat({ "5530,20,1061,0,4,", "101,20,1500,0,4,", "108,20,2000,0,4," }, "\n"), veryLong = 4 }
m.items = table.concat({ "5530,1061,20,1061", "101,75,20,75", "108,100,20,100" }, "\n")
m.scanAt, m.auctions, m.itemCount = T0, 3, 3
MW.I.ResetItems()
local got
FL.FindFlips(function(fl) got = fl end)
Advance(0.3)
local by = {}
for _, r in ipairs(got and got.rows or {}) do by[r.id] = r end
check(not by[5530], "Blinding Powder is not a vendor flip")
check(by[101] and by[108], "the others are")
for _, id in ipairs(FL.FlipWatchList()) do check(id ~= 5530, "nor watched for one") end

-- a vendor refuses Odd Thing: it stays in the bag, and the game says so
AddItem(108, 5)
FireEvent("MERCHANT_SHOW")
Advance(0.1)
PRINTS = {}
-- another error first: nothing learned
for b = 0, 4 do for s = 1, BAGSIZE do local e = BAGS[b][s] if e and e.itemID == 108 then C_Container.UseContainerItem(b, s) end end end
FireEvent("UI_ERROR_MESSAGE", 0, "Inventory is full.")
check(not (FL.DB().noVendor and FL.DB().noVendor[108]), "another error: nothing learned")
-- too long after: nothing learned
Advance(5)
FireEvent("UI_ERROR_MESSAGE", 0, ERR_VENDOR_DOESNT_BUY)
check(not (FL.DB().noVendor and FL.DB().noVendor[108]), "a refusal long after the use: not this item")
-- right after
for b = 0, 4 do for s = 1, BAGSIZE do local e = BAGS[b][s] if e and e.itemID == 108 then C_Container.UseContainerItem(b, s) end end end
FireEvent("UI_ERROR_MESSAGE", 0, ERR_VENDOR_DOESNT_BUY)
check(FL.DB().noVendor and FL.DB().noVendor[108], "refused right after selling it: learned")
check(FL.DB().sellPrices[108] == 0 and FL.SellPrice(108) == 0 and CW.SellPrice(108) == 0, "its price: nothing, in Craftwright too")
local said = table.concat(PRINTS, "\n")
check(said:find("Odd Thing: vendors won't buy it", 1, true), "said once (got " .. said .. ")")
PRINTS = {}
FireEvent("UI_ERROR_MESSAGE", 0, ERR_VENDOR_DOESNT_BUY)
check(not table.concat(PRINTS, "\n"):find("vendors won't buy", 1, true), "not said again")
FireEvent("MERCHANT_CLOSED")
got = nil
FL.FindFlips(function(fl) got = fl end)
Advance(0.3)
by = {}
for _, r in ipairs(got and got.rows or {}) do by[r.id] = r end
check(not by[108] and by[101], "Odd Thing drops off flips; Linen Cloth stays")
-- Other Thing used at a vendor, then the vendor closed: the same message away from it is about something else
AddItem(109, 1)
FireEvent("MERCHANT_SHOW")
for b = 0, 4 do for s = 1, BAGSIZE do local e = BAGS[b][s] if e and e.itemID == 109 then C_Container.UseContainerItem(b, s) end end end
FireEvent("MERCHANT_CLOSED")
FireEvent("UI_ERROR_MESSAGE", 0, ERR_VENDOR_DOESNT_BUY)
check(not (FL.DB().noVendor and FL.DB().noVendor[109]), "not at a vendor: nothing learned")

print(fails == 0 and "NO VENDOR OK" or ("NO VENDOR FAILS " .. fails))
