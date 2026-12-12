-- Flips stuck on the book from before 11 Dec 2026 (owner's pick of 11 Dec 2026): at login each stackable's held count
-- is cut to what this character has (bags, bank and mail, as MW.Fold counts). Gear is left alone: it may be waiting in
-- the mail since the last visit to the mailbox.
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[101] = { name = "Linen Cloth", icon = 8, stack = 20, sell = 100 }
ITEMS[103] = { name = "Silk Cloth", icon = 8, stack = 20, sell = 150 }
ITEMS[104] = { name = "Wool Cloth", icon = 8, stack = 20, sell = 120 }
ITEMS[105] = { name = "Mageweave Cloth", icon = 8, stack = 20, sell = 200 }
ITEMS[102] = { name = "Green Sword", icon = 7, stack = 1, sell = 5000 }
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
CraftwrightDB.autoRefresh = false
local MW = Marketwright
local FL = MW.Flips
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
-- the book as an older copy left it: 60 linen held (20 in the bags now), 40 silk (none left), 10 wool (30 in hand, some
-- your own), 20 mageweave (20 in the bank, 15 in the mail), and a sword bought and never collected
MarketwrightDB.flips = { flipBook = { life = { bought = 0, paid = 0, sold = 0, got = 0, cost = 0 }, held = { [MW.Me()] = {
  [101] = { n = 60, paid = 6000 }, [103] = { n = 40, paid = 4000 }, [104] = { n = 10, paid = 1000 },
  [105] = { n = 40, paid = 8000 }, [102] = { n = 1, paid = 3000 } } } } }
AddItem(101, 20)
AddItem(104, 30)
BAGS[-1][1] = { itemID = 105, stackCount = 20 }
MAIL[105] = 15
FireEvent("PLAYER_LOGIN")
Advance(0.1)
local _, held = FL.FlipBook()
check(held[101] and held[101].n == 60, "straight after login: not yet (bags may not be loaded)")
-- at a vendor when it's due: waits until you've left (a sale there may still be being judged)
FireEvent("MERCHANT_SHOW") Advance(0.1)
Advance(FL.HELD_CAP_AFTER + 1)
_, held = FL.FlipBook()
check(held[101] and held[101].n == 60, "at a vendor: not yet")
FireEvent("MERCHANT_CLOSED") Advance(0.1)
Advance(FL.HELD_CAP_AFTER + 1)
_, held = FL.FlipBook()
check(held[101] and held[101].n == 20 and math.abs(held[101].paid - 2000) < 0.01, "linen: cut to the 20 in the bags, the cost with it (got "
  .. tostring(held[101] and held[101].n) .. ")")
check(held[103] == nil, "silk: none left, off the book")
check(held[104] and held[104].n == 10 and held[104].paid == 1000, "wool: more in hand than held, left as it was")
check(held[105] and held[105].n == 35 and math.abs(held[105].paid - 7000) < 0.01, "mageweave: bank and mail count (got "
  .. tostring(held[105] and held[105].n) .. ")")
check(held[102] and held[102].n == 1 and held[102].paid == 3000, "the sword: gear is left alone")
-- /mw log names the item, never its number
local logged
for _, l in ipairs(MW.LogLines()) do if tostring(l):find("held at login", 1, true) and tostring(l):find("Linen Cloth", 1, true) then logged = tostring(l) end end
check(logged and not logged:find("101", 1, true), "the log line names Linen Cloth, not 101 (got " .. tostring(logged) .. ")")
-- once a login: a later fall in hand is the held check's to judge, not this
AddItem(101, 0)
local n = held[101].n
Advance(60)
check(held[101].n == n, "not done again in the session")
-- what's offered at a vendor: the 20 linen, never more
FireEvent("MERCHANT_SHOW") Advance(0.1)
local _, units = FL.FlipSellable()
check(units == 20 + 10, "at a vendor: the 20 linen and the 10 wool, nothing of your own (got " .. tostring(units) .. ")")
FireEvent("MERCHANT_CLOSED") Advance(0.1)

print(fails == 0 and "unit_flipheldcap OK" or ("unit_flipheldcap FAILS " .. fails))
