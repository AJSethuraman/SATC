-- What Craftwright had you buy that the route no longer needs: sold back at the AH; and crafting stops at the target
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[2840] = { name = "Copper Bar", icon = 1, stack = 20, sell = 2 }
ITEMS[2853] = { name = "Copper Bracers", icon = 5, stack = 1, sell = 20 }
ITEMS[2589] = { name = "Linen Cloth", icon = 8, stack = 20, sell = 1 }
ITEMS[2880] = { name = "Weak Flux", icon = 2, stack = 20, sell = 25 }
RECIPES[2663] = { spell = 2663, name = "Copper Bracers", skill = "Blacksmithing", item = 2853, makes = 1, reagents = { 2840, 2 }, yellow = 70, grey = 90, rank = 1 }
MARKET[2840] = 100; MARKET[2853] = 1; MARKET[2589] = 50
VENDOR[2880] = 10
KNOWN[2663] = true
ItemLocation = { CreateFromBagAndSlot = function(_, b, s) return { bag = b, slot = s } end }
POSTS = {}
C_AuctionHouse = {
  SupportsCopperValues = function() return true end,
  MakeItemKey = function(id) return { itemID = id } end,
  GetItemKeyInfo = function(key) return { isCommodity = false } end,
  GetItemCommodityStatus = function() return 1 end,
  IsSellItemValid = function() return true end,
  PostItem = function(loc, d, n, bid, buyout)
    local id = BAGS[loc.bag][loc.slot].itemID
    POSTS[#POSTS + 1] = { id = id, d = d, n = n, buyout = buyout }
    RemoveItem(id, n)
    return false
  end,
  CalculateItemDeposit = function(loc, d, n) return 12 * n end,
  IsThrottledMessageSystemReady = function() return true end,
  QueryOwnedAuctions = function() end,
  GetOwnedAuctions = function() return {} end,
  SendSearchQuery = function() end,
}
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
CraftwrightDB.autoRefresh = false
CraftwrightDB.target = { Blacksmithing = 60 }
FireEvent("PLAYER_LOGIN")
Advance(0.1)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
-- bought for a route that changed: 40 linen (the route has no use for it), 30 bars (it needs some), 10 flux (a vendor's)
AddItem(2589, 40) AddItem(2840, 30) AddItem(2880, 10)
local paid = CW.Paid()
paid[2589], paid[2840], paid[2880] = 40, 30, 10
PRICEDB[2589] = { b = 60, q = 300, t = SERVER - 600, v = 60 }
CW.Replan() Advance(0.1)
local need = CW.ForwardNeeds().need[2840] or 0
print(("  route needs %d bars"):format(need))
local left = {}
for _, t in ipairs(CW.Leftovers()) do left[t.id] = t end
check(left[2589] and left[2589].n == 40, "40 linen to sell back")
check(left[2840] and left[2840].total == 30 - need or (need >= 30 and not left[2840]), "only the bars the route won't use (got " .. tostring(left[2840] and left[2840].total) .. ")")
check(not left[2880], "a vendor's flux isn't sold back")
-- at the AH: a row to sell them back, after the rest
CW.UI.Show()
FireEvent("AUCTION_HOUSE_SHOW") Advance(1.5)
local L = CW.S.ahList
local row
for _, r in ipairs(L.rows) do if r.kind == "sell" and r.id == 2589 then row = r end end
check(row and row.head:find("sell back"), "a sell-back row")
CW.S.books[2589] = { t = CW.Now(), list = { { price = 60, qty = 300 } }, total = 300, unit = 60, commodity = true }
local a = CW.AHRowAction(row)
print("  " .. tostring(a and a.label) .. " | " .. tostring(a and a.sub))
check(a and a.label:find("^List %d+ Linen Cloth") and a.sub:find("^Sell back"), "list the linen")
a.run()
FireEvent("AUCTION_HOUSE_AUCTION_CREATED", 1) Advance(0.1)
check(row.done, "ticked off")
check(CW.Paid()[2589] == nil, "and out of what was bought for the route")
FireEvent("AUCTION_HOUSE_CLOSED") Advance(0.1)

-- crafting stops once the target's reached
CraftwrightDB.skip = {}
PROF.rank = 58
CW.Replan() Advance(0.1)
CW.S.crafting = { spell = 2663, total = 10, done = 0, at = GetTime(), lastAt = GetTime() }
local stopped = false
C_TradeSkillUI.StopRecipeRepeat = function() stopped = true end
FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "g", 2663) Advance(0.5)
check(not stopped and CW.S.crafting, "58: keeps going")
PROF.rank = 60
FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "g", 2663) Advance(0.5)
check(stopped and not CW.S.crafting, "60, the target: stopped")
print(fails == 0 and "LEFTOVER OK" or ("LEFTOVER FAILS " .. fails))
