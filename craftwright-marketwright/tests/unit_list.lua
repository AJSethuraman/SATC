-- Listing crafts: a day's sales (less what you have up) and the rest to a vendor, or all of them
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[2840] = { name = "Copper Bar", icon = 1, stack = 20, sell = 2 }
ITEMS[2853] = { name = "Copper Bracers", icon = 5, stack = 1, sell = 20 }
RECIPES[2663] = { spell = 2663, name = "Copper Bracers", skill = "Blacksmithing", item = 2853, makes = 1, reagents = { 2840, 2 }, yellow = 20, grey = 60, rank = 1 }
MARKET[2840] = 100; MARKET[2853] = 5000
KNOWN[2663] = true
-- the auction house, as much as posting needs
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
CW.DEFAULT_SHARE = 1   -- these check the rest with the whole market's sales; the share has its own test
FireEvent("ADDON_LOADED", "Craftwright")
FireEvent("PLAYER_LOGIN")
Advance(0.1)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local MW = Marketwright
MW.SoldPerDay = function(id) if id == 2853 then return 6, 20 end return nil end
local item = MW.Item
MW.Item = function(id) if id == 2853 then return 5000, 30, 5000, CW.Now() - 60 end return item(id) end

CraftwrightDB.resale = "ah" CraftwrightDB.minListed = 0
CraftwrightDB.made[CW.Char()] = { [2853] = 20 }
AddItem(2853, 20)
FireEvent("AUCTION_HOUSE_SHOW") Advance(0.5)
CW.S.ctx.ah = true
local function book(price, own) CW.S.books[2853] = { t = CW.Now(), list = { { price = price, qty = 30, own = own } }, total = 30, unit = price, commodity = false } end

-- no fresh price: check it first
CW.S.books[2853] = nil
local a = CW.ListAction()
check(a and a.label == "Check the price of Copper Bracers", "no fresh price: check it first (got " .. tostring(a and a.label) .. ")")
check(a and a.sub:find("To list 6") and a.sub:find("6 of yours sell a day"), "says how many and the pace (got " .. tostring(a and a.sub) .. ")")

-- a day's sales: 6 of the 20, just under the lowest (an item auction: whole silver)
book(5000)
local t = CW.ToList(2853)
check(t and t.n == 6, "a day's sales: 6 (got " .. tostring(t and t.n) .. ")")
a = CW.ListAction()
check(a and a.label == "List 6 Copper Bracers", "list 6 (got " .. tostring(a and a.label) .. ")")
check(a and a.sub:find("49s each") and a.sub:find("deposit 72c"), "49s each, deposit from the client (got " .. tostring(a and a.sub) .. ")")
local s = CW.Sellable()
check(s.kept == 6 and s.count == 14, "at a vendor: keeps the 6, sells 14 (kept " .. s.kept .. ", sells " .. s.count .. ")")
a.run()
check(POSTS[1] and POSTS[1].n == 6 and POSTS[1].buyout == 4900 and POSTS[1].d == 2, "posted 6 at 49s for 24 hours")
check(CW.Action().label:find("^Listing 6"), "waits for the auction house")
FireEvent("AUCTION_HOUSE_AUCTION_CREATED", 1)
Advance(0.1)
check(CW.S.listing == nil and CraftwrightDB.made[CW.Char()][2853] == 14, "listed: 14 left to account for")
check(CW.ToList(2853) == nil, "6 up already: nothing more to list today")
s = CW.Sellable()
check(s.kept == 0 and s.count == 14, "the other 14 go to the vendor (kept " .. s.kept .. ", sells " .. s.count .. ")")

-- your own listing is the lowest: level with it, not under
MW.AH.Listed = function() return 0 end
book(5000, true)
check(CW.ListPrice(CW.ToList(2853)) == 5000, "yours is the lowest: match it")
-- undercutting would go under the vendor price: not listed
book(5000)
CW.ToList(2853).vendor = 0
local saved = CW.SellPrice
CW.SellPrice = function(id) if id == 2853 then return 4800 end return saved(id) end
check(CW.ToList(2853) == nil, "AH barely over the vendor: not worth listing")
CW.SellPrice = saved

-- list them all: every one, and how many days that takes; the plan counts them all at the AH price
CraftwrightDB.listAll = true
t = CW.ToList(2853)
check(t and t.n == 14, "all of them: 14 (got " .. tostring(t and t.n) .. ")")
a = CW.ListAction()
check(a and a.sub:find("2 days for these"), "says the days (got " .. tostring(a and a.sub) .. ")")
s = CW.Sellable()
check(s.kept == 14 and s.count == 0, "nothing to the vendor (kept " .. s.kept .. ")")
local each, how = CW.Resale(2853, 20)
check(how == "market" and math.abs(each - 4750) < 1, "all 20 at the AH price less the cut (got " .. tostring(how) .. " " .. tostring(each) .. ")")
CraftwrightDB.listAll = false
each, how = CW.Resale(2853, 20)
check(how == "partial", "a day's sales: 6 at the AH, the rest at the vendor (got " .. tostring(how) .. ")")

-- the auction house refuses: said, and not counted
CraftwrightDB.listAll = true
book(5000)
CW.ListAction().run()
FireEvent("AUCTION_HOUSE_SHOW_ERROR", 10)
check(CW.S.listing == nil, "refused: not listing any more")
check(CW.S.msg and CW.S.msg.text:find("refused"), "says it was refused (got " .. tostring(CW.S.msg and CW.S.msg.text) .. ")")
-- an old price still keeps them for the auction house: only its usual price known, nothing searched lately
CW.S.listing = nil
RemoveItem(2853, 100) AddItem(2853, 14)
CraftwrightDB.made[CW.Char()] = { [2853] = 14 }
CraftwrightDB.listAll = false
CW.S.books = {}
MW.AH.Listed = function() return 0 end
MW.Item = function(id) if id == 2853 then return 5000, 30, 5000, CW.Now() - 5 * 3600 end return item(id) end
MW.History.Note(2853, 5000, 5000, CW.Now() - 5 * 3600)
check(CW.LiveUnit(2853) == nil, "no recent price")
check(CW.KeepForAH(2853) == 6, "still a day's sales held for the AH (got " .. tostring(CW.KeepForAH(2853)) .. ")")
s = CW.Sellable()
check(s.kept >= 6, "the vendor doesn't get them (kept " .. s.kept .. ")")
-- how many sell a day not known yet: hold them all
MW.SoldPerDay = function() return nil end
check(CW.KeepForAH(2853) == math.huge, "sales not known: keep them all")
MW.SoldPerDay = function(id) if id == 2853 then return 6, 20 end return nil end
-- away from the auction house with crafts to list: going there is a step
CW.S.ctx.ah = false
local trip = CW.ListTrip("bags are full")
check(trip and (trip.label:find("auction house") or (trip.sub or ""):find("list 6")), "a trip to list them (got " .. tostring(trip and trip.label) .. ")")
-- vendor mode, nothing made to sell: nothing held
CraftwrightDB.resale = "vendor"
CraftwrightDB.jobItems = nil
check(CW.KeepForAH(2853) == 0 and CW.ListTrip() == nil, "vendor mode: no listing")
print(fails == 0 and "LIST OK" or (fails .. " LIST FAILURES"))
