-- The money list open at the auction house keeps its rows on screen fresh: nobody is told when things sell or go up,
-- so they're searched again one at a time while nothing else waits, the longest unchecked first; UP follows.
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[2840] = { name = "Copper Bar", icon = 1, stack = 20, sell = 2 }
ITEMS[2853] = { name = "Copper Bracers", icon = 5, stack = 1, sell = 20 }
ITEMS[2589] = { name = "Linen Cloth", icon = 8, stack = 20, sell = 1 }
ITEMS[2996] = { name = "Bolt of Linen Cloth", icon = 8, stack = 10, sell = 25 }
ITEMS[2880] = { name = "Weak Flux", icon = 2, stack = 20, sell = 25 }
ITEMS[9999] = { name = "Breastplate", icon = 7, stack = 1, sell = 100 }
ITEMS[4343] = { name = "Brown Linen Pants", icon = 7, stack = 1, sell = 50 }
ITEMS[9261] = { name = "Iron Buckle", icon = 7, stack = 20, sell = 30 }
ITEMS[9251] = { name = "Plans: Iron Buckle", icon = 7, stack = 1, sell = 300 }
ITEMS[9262] = { name = "Heavy Thing", icon = 7, stack = 1, sell = 30 }
ITEMS[9263] = { name = "Junk Ring", icon = 7, stack = 1, sell = 30 }
-- known: bracers (you), bolts (your alt Stickler)
RECIPES[2663] = { spell = 2663, name = "Copper Bracers", skill = "Blacksmithing", item = 2853, makes = 1, reagents = { 2840, 2 }, yellow = 20, grey = 60, rank = 1 }
RECIPES[2963] = { spell = 2963, name = "Bolt of Linen Cloth", skill = "Tailoring", item = 2996, makes = 1, reagents = { 2589, 2 }, yellow = 25, grey = 35, rank = 1 }
-- not known: a trainer's breastplate (55), plans for a buckle from a vendor (50), one above your skill (70), one that
-- loses money (40), a second recipe for the bracers you already make (10); the alt's trainer pants (30)
RECIPES[2667] = { spell = 2667, name = "Breastplate", skill = "Blacksmithing", item = 9999, makes = 1, reagents = { 2840, 12, 2880, 2 }, yellow = 70, grey = 110, rank = 55 }
RECIPES[9201] = { spell = 9201, name = "Iron Buckle", skill = "Blacksmithing", item = 9261, makes = 1, reagents = { 2840, 3 }, yellow = 60, grey = 90, rank = 50 }
RECIPES[9202] = { spell = 9202, name = "Heavy Thing", skill = "Blacksmithing", item = 9262, makes = 1, reagents = { 2840, 3 }, yellow = 80, grey = 100, rank = 70 }
RECIPES[9203] = { spell = 9203, name = "Junk Ring", skill = "Blacksmithing", item = 9263, makes = 1, reagents = { 2840, 4 }, yellow = 50, grey = 80, rank = 40 }
RECIPES[9204] = { spell = 9204, name = "Second Bracers", skill = "Blacksmithing", item = 2853, makes = 1, reagents = { 2840, 1 }, yellow = 20, grey = 40, rank = 10 }
RECIPES[3914] = { spell = 3914, name = "Brown Linen Pants", skill = "Tailoring", item = 4343, makes = 1, reagents = { 2996, 2 }, yellow = 45, grey = 70, rank = 30 }
VENDOR[2880] = 95
VENDOR[9251] = 1200
LEARN_SRC[9201] = { kind = "item", item = 9251, dynamic = true }
KNOWN[2663] = true

-- this character: Hammer, a blacksmith at 60
function UnitName() return "Hammer" end
PROF.rank, PROF.max = 60, 75
C_SpellBook = { IsSpellKnown = function(spell) return KNOWN[spell] or false end }
local CW = LoadAddon()
CW.DEFAULT_SHARE = 1
local MW = Marketwright
MW.Sync.On = function() return false end
Hammerprice.Inventory.Characters = function()
  return {
    { guid = "Player-1", name = "Hammer-Forever", rec = { crafting = { professions = { Blacksmithing = { rank = 60 } }, known = { [2663] = true } } } },
    { guid = "Player-2", name = "Stickler", rec = { crafting = { professions = { Tailoring = { rank = 150 } }, known = { [2963] = true } } } },
  }
end
-- trainers seen: these recipes, at these fees, up to 75
Hammerprice.db.trainers = { [2667] = { rank = 55, cost = 500 }, [9203] = { rank = 40, cost = 100 }, [3914] = { rank = 30, cost = 200 },
                            [9202] = { rank = 70, cost = 900 } }
Hammerprice.Craft.Trainer = {
  Get = function(sp) return Hammerprice.db.trainers[sp] end,
  Cost = function(sp) local t = Hammerprice.db.trainers[sp] return t and t.cost end,
  Rank = function(sp) local t = Hammerprice.db.trainers[sp] return t and t.rank end,
}
-- the market
local PRICES = { [2853] = { 5000, 30, 5200 }, [2996] = { 300, 200, 310 }, [2840] = { 90, 500, 100 }, [2589] = { 35, 900, 40 },
                 [9999] = { 30000, 4, 31000 }, [4343] = { 600, 10, 640 }, [9261] = { 4000, 8, 4100 }, [9262] = { 9000, 3, 9100 },
                 [9263] = { 50, 20, 60 } }
local SOLD = { [2853] = 6, [2996] = 40, [9999] = 1, [4343] = 3, [9261] = 5, [9262] = 4, [9263] = 10 }
MW.SoldPerDay = function(id) return SOLD[id], 20 end

FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
CraftwrightDB.autoRefresh = false
CraftwrightDB.flipMin = nil
FireEvent("PLAYER_LOGIN")
Advance(16)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
-- the scan, 16 minutes ago
local m = MW.I.Market()
local lines = {}
for id, p in pairs(PRICES) do lines[#lines + 1] = id .. "," .. p[1] .. "," .. p[2] .. "," .. p[3] end
table.sort(lines)
m.items, m.scanAt = table.concat(lines, "\n"), SERVER - 960
MW.I.ResetItems()
CraftwrightDB.moneyScope = "mine"
CW.UI.ShowMoney()
local function visible(item) for _, f in ipairs(ALLFRAMES) do if rawget(f, "row") and f:IsVisible() and f.row.item == item then return f end end end
local onScreen = CW.UI.MoneyOnScreen()
local shown = {}
for _, r in ipairs(onScreen) do shown[r.item] = true end
check(#onScreen >= 2 and shown[2853] and shown[2996], "bracers and bolts on screen")
-- not at the auction house: nothing searched
AHCALLS = {}
Advance(10)
check(#AHCALLS == 0, "away from the auction house: no searches")
FireEvent("AUCTION_HOUSE_SHOW")
local function searches() local t = {} for _, c in ipairs(AHCALLS) do if c[1] == "search" then t[#t + 1] = c[2] end end return t end
for _ = 1, 40 do if #searches() > 0 then break end Advance(0.2) end
local s = searches()
check(s[1] and shown[s[1]], "a row on screen searched first (got " .. tostring(s[1]) .. ")")
-- the bracers: 12 up now, not 30
local first = s[1]
MW.AH.Deliver("commodity", 2853, { { price = 5000, qty = 12 } }, true)
if first ~= 2853 then MW.AH.Deliver("commodity", first, { { price = PRICES[first][1], qty = PRICES[first][2] } }, true) end
-- no faster than one every 3 seconds
Advance(2)
check(#searches() == 1, "one at a time, a few seconds apart")
Advance(1.5)
check(#searches() == 2, "the next about 3 seconds after")
-- each crafted thing on screen, then their materials
for _ = 1, 12 do
  Advance(3.2)
  local ss = searches()
  local id = ss[#ss]
  if id and id ~= first then
    local p = PRICES[id]
    MW.AH.Deliver("commodity", id, p and { { price = p[1], qty = p[2] } } or {}, true)
  end
end
s = searches()
local idx = {}
for i, id in ipairs(s) do idx[id] = idx[id] or i end
print("  searched: " .. table.concat(s, " "))
check(idx[2853] and idx[2996], "both crafted rows searched")
check(idx[2840] and idx[2589], "then the materials (copper bars, linen)")
check(idx[2840] > idx[2853] and idx[2840] > idx[2996], "crafted things before materials")
check(not idx[2880], "a vendor's flux isn't searched")
local seen = {}
local twice = false
for _, id in ipairs(s) do if seen[id] then twice = true end seen[id] = true end
check(not twice, "nothing searched twice while it's fresh")
-- UP on screen follows the search
Advance(7)
local rb = visible(2853)
check(rb and rb.row.listed == 12, "bracers' listed now 12 (got " .. tostring(rb and rb.row.listed) .. ")")
-- all fresh: quiet
local n = #searches()
Advance(30)
check(#searches() == n, "all fresh: nothing more")
-- two minutes on: the crafted things again
SERVER = SERVER + 130
Advance(100)
check(#searches() > n, "two minutes on: checked again")
-- you type in the auction house's search box: ours wait a few seconds
n = #searches()
CW.S.mwatch.next = 0
C_AuctionHouse = C_AuctionHouse or {}
C_AuctionHouse.GetItemKeyInfo = function() return { isCommodity = true } end
MW.NoteBrowse({ { itemKey = { itemID = 2996, itemLevel = 0, itemSuffix = 0 }, minPrice = 300, totalQuantity = 150 } })
Advance(3)
check(#searches() == n, "you're using the house's list: ours wait")
-- something you clicked goes first
CW.S.mwatch.cur = nil
CW.S.checking = { id = 999, at = GetTime() }
Advance(30)
local m1 = #searches()
Advance(10)
check(#searches() == m1, "waits while a click's search is out")
CW.S.checking = nil
-- the money list closed: nothing
_G.CraftwrightMoney:Hide()
Advance(5)
local b2 = #searches()
SERVER = SERVER + 400
Advance(200)
check(#searches() == b2, "the money list closed: no searches")
print(fails == 0 and "MONEY WATCH OK" or ("MONEY WATCH FAILS " .. fails))
