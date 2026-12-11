-- Craftwright's prices for a craft's materials (Craftwright/Profit.lua): a material last seen days ago isn't called
-- the auction house's price; a material the row makes is never one to "buy now"; a spike's "at its usual" counts the
-- deposits lost as the hold line does; On hand counts one listing for a stackable craft, as the crafts list does.
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[2589] = { name = "Linen Cloth", icon = 8, stack = 20, sell = 1 }
ITEMS[2996] = { name = "Bolt of Linen Cloth", icon = 8, stack = 10, sell = 25 }
ITEMS[4343] = { name = "Brown Linen Pants", icon = 7, stack = 1, sell = 50 }
RECIPES[2963] = { spell = 2963, name = "Bolt of Linen Cloth", skill = "Tailoring", item = 2996, makes = 1, reagents = { 2589, 2 }, yellow = 25, grey = 35, rank = 1 }
RECIPES[3914] = { spell = 3914, name = "Brown Linen Pants", skill = "Tailoring", item = 4343, makes = 1, reagents = { 2996, 2 }, yellow = 45, grey = 70, rank = 30 }
function UnitName() return "Stickler" end
function GetProfessionInfo() return "Tailoring", 1, 150, 300, 0, 0, 197 end
C_SpellBook = { IsSpellKnown = function(spell) return spell == 2963 or spell == 3914 end }
C_Spell.GetSpellInfo = function(spell) if spell == 2963 then return { castTime = 2000 } end return nil end
local CW = LoadAddon()
CW.DEFAULT_SHARE = 1
local MW = Marketwright
Hammerprice = Hammerprice or { Inventory = {} }
Hammerprice.Inventory.Characters = function()
  return { { guid = "Player-1", name = "Stickler-Forever", rec = { crafting = { professions = { Tailoring = { rank = 150 } }, known = { [2963] = true, [3914] = true } } } } }
end
local PRICES = { [2996] = { 300, 200, 310 }, [2589] = { 35, 900, 40 }, [4343] = { 2000, 10, 2100 } }
local SEEN = {}   -- seconds ago each was last seen; 10 minutes when not said
local SOLD = { [2996] = 40, [4343] = 3 }
MW.Item = function(id)
  local p, at = PRICES[id], SERVER - (SEEN[id] or 600)
  if p then return p[1], p[2], p[3], at end
  return nil, 0, nil, at
end
MW.SoldPerDay = function(id) return SOLD[id], 20 end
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
local function rowOf(item) for _, r in ipairs(P.Find("me")) do if r.item == item then return r end end end

-- 1. a material's price by its age
local each, from = P.BuyPrice(2589)
check(each == 40 and from == "ah", "linen seen 10 minutes ago: the auction house's (got " .. tostring(each) .. " " .. tostring(from) .. ")")
local bolt = rowOf(2996)
check(bolt and bolt.mats[1].from == "ah" and not bolt.stale, "the bolt's row: linen from the auction house, not stale")
SEEN[2589] = 5 * 86400
check(CW.Fresh(2589) == "old", "linen seen 5 days ago: Craftwright calls it old")
each, from = P.BuyPrice(2589)
check(each == 40 and from == "old", "the money list still prices it at 40c, and says it's old (got " .. tostring(each) .. " " .. tostring(from) .. ")")
bolt = rowOf(2996)
check(bolt and math.abs(bolt.cost - 80) < 0.01 and bolt.mats[1].from == "old" and bolt.stale == true,
  "the bolt's row keeps its cost, with the material and the row marked old")
check(P.MadeCost(2963) ~= nil and P.CraftCost(2996) == 80, "the cost kept for a craft and the tooltip's still have a price")
-- with no time given at all (an older Marketwright): as before
do
  local real = MW.Item
  MW.Item = function(id) local p = PRICES[id] if p then return p[1], p[2], p[3] end return nil, 0 end
  each, from = P.BuyPrice(2589)
  check(each == 40 and from == "ah", "no time given: the auction house's, as before")
  MW.Item = real
end

-- 2. P.Hold's cheap materials: only ones bought on the auction house at a price seen lately
local realGet = MW.History.Get
local USUAL = { [4343] = { 2500, 5 }, [2996] = { 300, 5 }, [2589] = { 100, 5 } }
MW.History.Get = function(id) local u = USUAL[id] if u then return u[1], nil, SERVER, u[2] end return realGet(id) end
SEEN[2589] = nil
local pants = rowOf(4343)
check(pants and pants.mats[1].from == "make" and pants.mats[1].each == 80 and pants.mats[1].buy == 310, "pants: bolts made, 80c against 3s 10c to buy")
local h = P.Hold(pants)
check(h and #h.cheap == 0, "a bolt made from linen is not one to buy now (got " .. tostring(h and h.cheap[1] and h.cheap[1].id) .. ")")
bolt = rowOf(2996)
h = P.Hold(bolt)
check(h and #h.cheap == 1 and h.cheap[1].id == 2589, "linen bought at 40c against its usual 1s: still said")
SEEN[2589] = 5 * 86400
bolt = rowOf(2996)
h = P.Hold(bolt)
check(h and #h.cheap == 0, "linen last seen 5 days ago: not a price to buy at now")
SEEN[2589] = nil

-- 3. a spike's "at its usual": less the deposits lost, as the hold line counts it
USUAL[2996] = { 100, 5 }
bolt = rowOf(2996)
bolt.depositLoss = nil
local s = P.Spike(bolt)
check(s and math.abs(s.atUsual - 15) < 0.01, "no deposits lost: 95c less 80c")
bolt.depositLoss = 6
s = P.Spike(bolt)
check(s and math.abs(s.atUsual - 9) < 0.01, "6c of deposits lost each: 9c (got " .. tostring(s and s.atUsual) .. ")")
h = P.Hold(bolt)
check(h and math.abs(h.hold - s.atUsual) < 0.01, "the same figure as the hold line's")
MW.History.Get = realGet

-- 4. listings: a stackable craft goes up in one listing however many (Marketwright posts them in one), on the crafts
-- list and on On hand alike
check(P.Listings(2996, 60) == 1 and P.Listings(2996, 3) == 1, "60 bolts: one listing")
check(P.Listings(4343, 3) == 3, "3 pants: one each")
CraftwrightDB.times = CraftwrightDB.times or {}
CraftwrightDB.times.list = { 10, 10, 10 }
AddItem(2589, 200)
local plan = P.OnHand("me")
local c
for _, x in ipairs(plan.crafts) do if x.item == 2996 then c = x end end
check(c and c.onN > 10 and c.onT == c.onN * 2, "On hand: more than a stack of bolts, 2 seconds each (got " .. tostring(c and c.onN) .. ")")
check(c and c.onHands == c.onT + 10, "one listing's 10 seconds on top (got " .. tostring(c and c.onHands and c.onHands - c.onT) .. ")")
bolt = rowOf(2996)
check(bolt and bolt.handsParts and bolt.handsParts.lists == 1, "the crafts list: one listing too")

print(fails == 0 and "FIX CWPROFIT PRICES OK" or ("FIX CWPROFIT PRICES FAILS " .. fails))
