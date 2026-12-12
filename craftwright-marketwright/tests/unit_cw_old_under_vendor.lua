-- A material whose last auction house price is over 3 hours old and under what a vendor sells it for is costed at
-- the vendor's price (the owner, 11 Dec 2026, question 21): a vendor's price can always be paid, a days-old listing
-- may be gone. A fresh auction house price under the vendor's still wins; an old one with no vendor stays "old".
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[2589] = { name = "Linen Cloth", icon = 8, stack = 20, sell = 1 }
ITEMS[2996] = { name = "Bolt of Linen Cloth", icon = 8, stack = 10, sell = 25 }
ITEMS[2320] = { name = "Coarse Thread", icon = 8, stack = 20, sell = 2 }
RECIPES[2963] = { spell = 2963, name = "Bolt of Linen Cloth", skill = "Tailoring", item = 2996, makes = 1, reagents = { 2589, 2, 2320, 1 }, yellow = 25, grey = 35, rank = 1 }
VENDOR[2320] = 10
function UnitName() return "Stickler" end
function GetProfessionInfo() return "Tailoring", 1, 150, 300, 0, 0, 197 end
C_SpellBook = { IsSpellKnown = function(spell) return spell == 2963 end }
local CW = LoadAddon()
CW.DEFAULT_SHARE = 1
local MW = Marketwright
local PRICES = { [2996] = { 300, 200, 310 }, [2589] = { 35, 900, 40 }, [2320] = { 6, 50, 7 } }
local SEEN = {}   -- seconds ago each was last seen; 10 minutes when not said
MW.Item = function(id)
  local p, at = PRICES[id], SERVER - (SEEN[id] or 600)
  if p then return p[1], p[2], p[3], at end
  return nil, 0, nil, at
end
MW.SoldPerDay = function(id) if id == 2996 then return 40, 20 end return nil end
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
FireEvent("PLAYER_LOGIN")
Advance(16)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local P = CW.Profit
CW.Book.Known.Makers = function(id)
  local out = {}
  for sp, r in pairs(RECIPES) do if r.item == id then out[#out + 1] = sp end end
  return out
end

-- thread: a vendor sells it for 10c, the auction house's typical is 7c
local each, from = P.BuyPrice(2320)
check(each == 7 and from == "ah", "seen 10 minutes ago at 7c, a vendor's 10c: the auction house's (got " .. tostring(each) .. " " .. tostring(from) .. ")")
SEEN[2320] = 5 * 86400
each, from = P.BuyPrice(2320)
check(each == 10 and from == "vendor", "seen 5 days ago at 7c, a vendor's 10c: the vendor's (got " .. tostring(each) .. " " .. tostring(from) .. ")")
SEEN[2320] = 4 * 3600
each, from = P.BuyPrice(2320)
check(each == 10 and from == "vendor", "seen 4 hours ago: the vendor's (got " .. tostring(each) .. " " .. tostring(from) .. ")")
SEEN[2320] = 2 * 3600
each, from = P.BuyPrice(2320)
check(each == 7 and from == "ah", "seen 2 hours ago: still the auction house's (got " .. tostring(each) .. " " .. tostring(from) .. ")")
-- the bolt's cost follows: 2 linen at 40c and one thread at the vendor's 10c
SEEN[2320] = 5 * 86400
local made = P.CraftCost(2996)
check(made == 90, "the bolt costs 90c with the thread at the vendor's (got " .. tostring(made) .. ")")
-- linen: no vendor sells it, old: the old price, marked old, as before
SEEN[2589] = 5 * 86400
each, from = P.BuyPrice(2589)
check(each == 40 and from == "old", "linen, no vendor, 5 days old: 40c marked old (got " .. tostring(each) .. " " .. tostring(from) .. ")")

print(fails == 0 and "unit_cw_old_under_vendor OK" or ("unit_cw_old_under_vendor: " .. fails .. " FAILED"))
