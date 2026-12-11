-- What you hold and what Craftwright knows of an item:
--   a purchase on its way by mail is still counted when the bags gain that item some other way
--   a purchase doesn't make an old look at an item's listings a fresh one
--   an item's name, once the game gave it, is kept for when the game hasn't loaded it (CW.KnownName)
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[3860] = { name = "Mithril Bar", icon = 1, stack = 20, sell = 2 }
ITEMS[2840] = { name = "Copper Bar", icon = 1, stack = 20, sell = 2 }
ITEMS[2853] = { name = "Copper Bracers", icon = 5, stack = 1, sell = 20 }
RECIPES[2663] = { spell = 2663, name = "Copper Bracers", skill = "Blacksmithing", item = 2853, makes = 1, reagents = { 2840, 2 }, yellow = 50, grey = 60, rank = 1 }
MARKET[2840] = 100; MARKET[2853] = 1
KNOWN[2663] = true
local CW = LoadAddon()
for _, f in ipairs({ "Flags.lua", "Writs.lua" }) do assert(loadfile(MW_ROOT .. "/" .. f))("Marketwright", {}) end
CraftwrightDB = { seen = true, autoTravel = false }
FireEvent("ADDON_LOADED", "Craftwright")
FireEvent("PLAYER_LOGIN")
Advance(0.1)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local function held(id) local a, b, c = CW.Held(id) return a, b, c, a + b + c end

-- bought 20, on their way; 20 more reach the bags from somewhere else (bank, vendor, a craft, a trade)
CW.NoteBought(3860, 20)
local bags, bank, mail, all = held(3860)
check(bags == 0 and mail == 20, "bought: 20 on their way (got " .. bags .. " in bags, " .. mail .. " by mail)")
AddItem(3860, 20)
bags, bank, mail, all = held(3860)
check(bags == 20 and mail == 20 and all == 40, "20 more from elsewhere: 40 held, the purchase still on its way (got " .. bags .. " + " .. mail .. ")")
-- part of it: still the whole purchase
RemoveItem(3860, 15)
bags, bank, mail = held(3860)
check(mail == 20, "a few in the bags: the purchase is still 20 by mail (got " .. mail .. ")")
-- the mailbox read after the purchase: Marketwright's count has it from then on
SERVER = SERVER + 60
local inv = Marketwright.Inventory
local mailAt = inv.MailAt
local boughtAt = CW.Now() - 60
inv.MailAt = function() return boughtAt - 10 end   -- last read before the purchase
check(CW.InTransit(3860) == 20, "set-up: not read after it yet")
inv.MailAt = function() return CW.Now() + 5 end
check(CW.InTransit(3860) == 0, "the mailbox read after the purchase: no longer counted apart")
inv.MailAt = mailAt
-- over a day old: forgotten
CW.NoteBought(3860, 5)
SERVER = SERVER + 86401
check(CW.InTransit(3860) == 0, "after a day: forgotten")
RemoveItem(3860, 1000)

-- a purchase doesn't make an old look a fresh one
local T0 = CW.Now()
CW.S.books[2840] = { t = T0, list = { { price = 100, qty = 50 } }, total = 50, unit = 100, commodity = true }
SERVER = SERVER + 29 * 60
CW.S.ctx.ah = true
CW.S.quote = { id = 2840, n = 10, total = 1000, confirmed = true, at = GetTime() }
FireEvent("COMMODITY_PURCHASE_SUCCEEDED")
local b = CW.S.books[2840]
check(b.total == 40, "the 10 bought are off the book (got " .. tostring(b.total) .. ")")
check(b.t == T0, "and the book is as old as the look that made it (moved by " .. tostring(b.t - T0) .. " s)")
check(b.commodity == true, "its kind is kept")
SERVER = SERVER + 2 * 60
local _, kind = CW.LiveUnit(2840)
check(kind ~= "live", "31 minutes after the look: not live any more (got " .. tostring(kind) .. ")")
CW.S.ctx.ah = false

-- names kept
check(CW.ItemName(2840) == "Copper Bar", "the game's name")
check(CraftwrightDB.names and CraftwrightDB.names[2840] == "Copper Bar", "kept in saved data")
local bar = ITEMS[2840]
ITEMS[2840] = nil   -- next session: the game hasn't loaded it
check(CW.KnownName(2840) == "Copper Bar", "KnownName: the kept name")
check(CW.ItemName(2840) == "Copper Bar", "not loaded: still named (got " .. tostring(CW.ItemName(2840)) .. ")")
check(CW.ItemName(999999) == "Item 999999" and CW.KnownName(999999) == nil, "nothing kept: a number, as a last resort")
ITEMS[2840] = bar
-- what a writ wants, straight from Marketwright's list of them
local W = Marketwright.Writs
if W and W.LIST and W.LIST[1] then
  local want, item, writ = W.LIST[1][1], W.LIST[1][2], W.LIST[1][3]
  check(CW.KnownName(item) == want, "a writ's item is named by the writ list (got " .. tostring(CW.KnownName(item)) .. ")")
  check(CW.KnownName(writ) == "Craftsman's Writ: " .. want, "and the writ itself")
else
  check(false, "set-up: Marketwright's writ list isn't loaded")
end

print(fails == 0 and "unit_fix_cwcore_held OK" or ("unit_fix_cwcore_held: " .. fails .. " FAILED"))
