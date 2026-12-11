-- At the auction house, from the review of 11 Dec 2026:
--   a sweep's find that can't be a flip (its vendor price in doubt) isn't searched, and one whose check came back with
--   nothing to buy isn't searched again after every sweep while its lowest price is no lower;
--   a bid the game turns away for want of a press is put right at once, and a waiting press never bids by itself after;
--   the wait log says your own browsing when that's what our searches wait for, not "the game said too fast";
--   a stack bought says "In your bags.", gear "They come by mail.".
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[101] = { name = "Linen Cloth", icon = 8, stack = 20, sell = 100 }
ITEMS[102] = { name = "Green Sword", icon = 7, stack = 1, sell = 5000 }
ITEMS[103] = { name = "Iron Bar", icon = 7, stack = 20, sell = 200 }
ITEMS[120] = { name = "Bottled Scream", icon = 8, stack = 20, sell = 25000 }
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
CraftwrightDB.autoRefresh = false
FireEvent("PLAYER_LOGIN")
local FL = Marketwright.Flips
local MW, S = Marketwright, FL.S
FL.DB().on = true
Advance(0.1)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local d = FL.DB()
local m = MW.I.Market()
local T0 = GetServerTime() - 600
m.prev = { t = T0, enc = "csv", veryLong = 4, data = "key,count,buyout,minBid,timeLeft,owner\n"
  .. "101,1,99,0,4,\n101,500,75000,0,4,\n102,1,3000,0,4,\n120,1433,14308505,0,4," }
m.items = "101,99,501,150\n102,3000,1,3000\n120,9985,1433,9985"
m.scanAt, m.auctions, m.itemCount = T0, 4, 3
MW.I.ResetItems()
for id in pairs(ITEMS) do FL.SellPrice(id) end
d.vendorDoubt = { [120] = GetServerTime() }   -- a vendor came up short on it
local searches, bids = {}, {}
local S0 = MW.AH.Search
MW.AH.Search = function(id, ...) searches[#searches + 1] = id return S0(id, ...) end
local B0 = MW.AH.BuyAuction
MW.AH.BuyAuction = function(id, pay) bids[#bids + 1] = id return B0(id, pay) end
local function count(id) local n = 0 for _, x in ipairs(searches) do if x == id then n = n + 1 end end return n end
FireEvent("AUCTION_HOUSE_SHOW") Advance(1.5)
FL.UI.Render() Advance(0.5)
local LISTED = {
  [101] = { "commodity", { { price = 99, qty = 1 }, { price = 150, qty = 500 } } },
  [102] = { "item", { { price = 3000, qty = 1, buyout = 3000, auctionID = 11 } } },
  [103] = { "commodity", { { price = 150, qty = 40 } } },
  [120] = { "commodity", { { price = 9985, qty = 1433 } } },
}
local function answer(n)
  for _ = 1, n or 10 do
    Advance(0.3)
    local w = S.watch
    if w and w.cur and LISTED[w.cur.id] then
      local l = LISTED[w.cur.id]
      local copy = {}
      for i, x in ipairs(l[2]) do copy[i] = { price = x.price, qty = x.qty, buyout = x.buyout, auctionID = x.auctionID } end
      MW.AH.Deliver(l[1], w.cur.id, copy, true)
    end
  end
end
answer()

-- 1. five sweeps showing the same two finds that come to nothing
searches = {}
for _ = 1, 5 do
  FL.FlipLooked({ [101] = { b = 99, q = 501 }, [120] = { b = 9985, q = 1433 } })
  check(not (S.flipHot and S.flipHot[120]), "a vendor price in doubt: not a find")
  answer()
end
check(count(120) == 0, "the doubted one is never searched (got " .. count(120) .. ")")
check(count(101) <= 1, "one unit 1c under, checked and nothing to buy: not searched again each sweep (got " .. count(101) .. ")")
-- lower now than when it was checked: news, searched again
local before = count(101)
FL.FlipLooked({ [101] = { b = 60, q = 501 } })
check(S.flipHot and S.flipHot[101], "listed lower than at the empty check: searched again")
answer()
check(count(101) == before + 1, "once")
-- and the memory is short: a few minutes on, it's looked at again
Advance(FL.MISS_KEEP + 1)
before = count(101)
FL.FlipLooked({ [101] = { b = 60, q = 501 } })
check(S.flipHot and S.flipHot[101], "after a few minutes: searched again at the same price")
answer()
-- a real find is not held back: ready after its check, and no miss kept
searches = {}
FL.FlipLooked({ [103] = { b = 150, q = 40 } })
answer()
local bar
for _, r in ipairs(S.flips and S.flips.rows or {}) do if r.id == 103 then bar = r end end
check(count(103) == 1 and bar and FL.FlipIsReady(bar), "a real flip the sweep found: checked and ready")
check(not (S.flipMiss and S.flipMiss[103]), "and not remembered as a miss")
-- leaving the house forgets them
FireEvent("AUCTION_HOUSE_CLOSED") Advance(0.1)
check(S.flipMiss == nil, "the house closed: misses forgotten")

-- 2. a waiting press, and a bid the game turns away
FireEvent("AUCTION_HOUSE_SHOW") Advance(1.5)
FL.UI.Render() Advance(0.5)
answer(20)
local sword
for _, r in ipairs(S.flips and S.flips.rows or {}) do if r.id == 102 then sword = r end end
check(sword and FL.FlipIsReady(sword), "set up: the sword is checked and ready")
-- a press on it: the bid goes; the game says it wanted a press
bids = {}
FL.FlipDo(sword)
check(#bids == 1 and S.flipBuy, "set up: a bid is out")
PRINTS = {}
FireEvent("ADDON_ACTION_FORBIDDEN", "Marketwright", "C_AuctionHouse.PlaceBid()")
check(S.flipBuy == nil, "the game turned the bid away: not left waiting 10 s for an answer")
check(S.flipReady == sword and FL.FlipIsReady(sword), "the sword is still ready to buy")
check(S.msg and S.msg.text == "The game wants a click to buy. Click Buy.", "and says what to do (got " .. tostring(S.msg and S.msg.text) .. ")")
check(d.bidByClick == true, "kept: bids go by a press from now on")
local a = FL.FlipNext()
check(a and a.row == sword and a.can and a.n == 1, "a press buys it again (nothing counted as bid on)")
-- now a press that has to wait for the house, on the ready sword: when the house frees it does not bid by itself
S.checking = { id = 101, at = GetTime() }
bids = {}
FL.FlipDo(sword)
check(S.flipWant and S.flipWant.row == sword, "the press waits for the house")
S.checking = nil
sword.live.at = GetTime()
Advance(0.3)
check(#bids == 0, "the house is free: no bid from the timer (got " .. #bids .. ")")
check(S.flipWant == nil and S.flipReady == sword, "the sword is what a press buys")
check(S.msg and S.msg.text == "Green Sword ready. Press to buy.", "says so (got " .. tostring(S.msg and S.msg.text) .. ")")
-- where the game has never turned a bid away, the waiting press still goes by itself (the owner, 6 Dec 2026: "i have
-- to like spam the button/hot key for it to actually buy")
d.bidByClick = nil
S.checking = { id = 101, at = GetTime() }
FL.FlipDo(sword)
S.checking = nil
sword.live.at = GetTime()
bids = {}
Advance(0.3)
check(#bids == 1, "no refusal seen: the waiting press buys when the house frees (got " .. #bids .. ")")
S.flipBuy = nil
-- a stack whose price the game wants a press for: the same
d.startByClick = true
bar = nil
for _, r in ipairs(S.flips and S.flips.rows or {}) do if r.id == 103 then bar = r end end
if not bar then
  bar = { kind = "flip", id = 103, sell = 200, low = 150, t = CW.Now(), src = "live", ord = 0 }
  table.insert(S.flips.rows, 1, bar)
end
FL.FlipLive(bar, "commodity", { { price = 150, qty = 40 } }, false, true)
check(FL.FlipIsReady(bar), "set up: the bars are ready")
S.checking = { id = 101, at = GetTime() }
FL.FlipDo(bar)
check(S.flipWant and S.flipWant.row == bar, "the press on the bars waits")
S.checking = nil
AHCALLS = {}
Advance(0.3)
check(S.quote == nil and S.flipWant == nil and S.flipReady == bar, "the house is free: no price asked for from the timer")
check(S.msg and S.msg.text == "Iron Bar ready. Press to buy.", "says so (got " .. tostring(S.msg and S.msg.text) .. ")")
d.startByClick = nil

-- 3. why our searches wait
S.bgQuiet, S.bgWhy = nil, nil
S.flipWant, S.checking, S.flipBuy, S.quote = nil, nil, nil, nil
local function why()
  local keep = FL.Busy
  FL.Busy = function() return false end
  local w = FL.CheckBlocked({})
  FL.Busy = keep
  return w
end
FL.BgQuiet(4, "you browsing the auction house")
check(S.bgQuiet == GetTime() + 4 and why() == "you browsing the auction house", "browsing: the log says so (got " .. tostring(why()) .. ")")
FireEvent("UI_ERROR_MESSAGE", 0, "You're doing that too fast")
check(S.bgQuiet == GetTime() + 10 and why() == "the game said too fast", "then the game says too fast: that")
FL.BgQuiet(4, "you browsing the auction house")
check(S.bgQuiet == GetTime() + 10 and why() == "the game said too fast", "a browse inside the longer wait doesn't take its name or shorten it")
Advance(11)
check(why() ~= "the game said too fast" and why() ~= "you browsing the auction house", "over: neither")
FL.BgQuiet(4, "you browsing the auction house")
check(why() == "you browsing the auction house", "a browse after it: browsing")
S.bgQuiet, S.bgWhy = GetTime() + 5, nil
check(why() == "the game said too fast", "a wait with no reason kept: as before")
S.bgQuiet = nil

-- 4. the row's tooltip once bought
FL.UI.Render() Advance(0.2)
local got
for _, f in ipairs(ALLFRAMES or {}) do
  if type(f) == "table" and rawget(f, "scripts") and f.scripts.OnEnter and rawget(f, "row") and f.row.kind == "flip" then got = f break end
end
if got then
  local real = got.row
  got.row = { kind = "flip", id = 103, sell = 200, done = true, got = 40, inBags = true }
  TIP = {} got.scripts.OnEnter(got)
  check(table.concat(TIP, " | "):find("Bought 40. In your bags.", 1, true), "a stack bought: in your bags (got " .. table.concat(TIP, " | ") .. ")")
  got.row = { kind = "flip", id = 102, sell = 5000, done = true, got = 1 }
  TIP = {} got.scripts.OnEnter(got)
  check(table.concat(TIP, " | "):find("Bought 1. They come by mail.", 1, true), "gear bought: by mail (got " .. table.concat(TIP, " | ") .. ")")
  got.row = real
else
  check(false, "no flip row on the panel to read a tooltip from")
end
-- and the buy itself marks the row
S.quote = { id = 103, n = 40, total = 6000, confirmed = true, at = GetTime(),
            flip = { row = bar, worth = 8000, expect = 6000 } }
FireEvent("COMMODITY_PURCHASE_SUCCEEDED") Advance(0.1)
check(bar.done and bar.inBags == true, "a stack's buy marks its row as in your bags")

FireEvent("AUCTION_HOUSE_CLOSED") Advance(0.1)
print(fails == 0 and "unit_fix_mwflips_house OK" or ("unit_fix_mwflips_house FAILS " .. fails))
