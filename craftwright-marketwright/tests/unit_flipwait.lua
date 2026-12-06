-- A press to check a flip while the auction house is busy waits for it, and goes the moment it's free, ahead of the
-- searches in the background, instead of saying "Click again in a moment" (26 times in 30 seconds on 5 Dec 2026,
-- while the owner browsed the house). An answer worth buying plays the flip sound. A wait the house never ends is
-- dropped after 20 seconds, with a message.
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[101] = { name = "Linen Cloth", icon = 8, stack = 20, sell = 100 }
ITEMS[103] = { name = "Iron Bar", icon = 7, stack = 20, sell = 200 }
local SOUNDS = {}
function PlaySound(s) SOUNDS[#SOUNDS + 1] = s end
C_AuctionHouse = C_AuctionHouse or {}
C_AuctionHouse.GetItemKeyInfo = function(key) return { isCommodity = (ITEMS[key.itemID] and ITEMS[key.itemID].stack or 1) > 1 } end
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
CraftwrightDB.autoRefresh = false
FireEvent("PLAYER_LOGIN")
local FL = Marketwright.Flips
FL.DB().on = true   -- vendor flips: off until turned on
FL.DB().startByClick = true   -- the owner's client: the game wants a press for the price
Advance(0.1)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local MW, S = Marketwright, FL.S
for id in pairs(ITEMS) do FL.SellPrice(id) end
local SWEEPS, ENDS, sweeping = 0, 0, false
MW.AH.Sweep = function() SWEEPS = SWEEPS + 1 sweeping = true return true end
MW.AH.Sweeping = function() return sweeping and GetTime() or nil end
MW.AH.SweepEnd = function() ENDS = ENDS + 1 sweeping = false end
MW.AH.LastSweep = function() return GetTime() end   -- no new sweep of its own while this runs
local ready = true
MW.AH.Ready = function() return ready end
CW.UI.Show() Advance(0.1)
FireEvent("AUCTION_HOUSE_SHOW") Advance(1.5)
FL.UI.Render() Advance(0.1)
local function searches(id)
  local n = 0
  for _, c in ipairs(AHCALLS) do if c[1] == "search" and (not id or c[2] == id) then n = n + 1 end end
  return n
end

-- a row from the scan, not checked: the quick buy key, with the house busy
FL.FindFlips()
S.flips = S.flips or { rows = {} }
S.flips.rows = { { kind = "flip", id = 103, sell = 200, low = 150, n = 30, cost = 4500, profit = 1500, ord = 1, t = CW.Now(), src = "scan" } }
local row = S.flips.rows[1]
S.flipReady, S.checking = nil, nil
ready = false
sweeping = true
AHCALLS = {}
Marketwright_FlipBuy()
check(searches() == 0, "busy: nothing sent yet")
check(S.flipWant and S.flipWant.row == row, "busy: the check waits")
check(S.msg and S.msg.text == "Checking Iron Bar when the auction house is free.", "says it waits (got " .. tostring(S.msg and S.msg.text) .. ")")
Advance(0.5)
check(ENDS >= 1 and not sweeping, "a sweep under way stops for it")
check(searches() == 0, "still busy: still nothing")
-- free: the check goes first, before anything in the background
ready = true
Advance(0.25)
check(searches(103) == 1 and searches() == 1, "free: the check goes, alone (got " .. searches(103) .. " of " .. searches() .. ")")
check(S.flipWant == nil and S.checking and S.checking.flip == row, "and it's the check now")
-- its answer: 30 under the vendor price, ready to buy, with the sound. The flip list closed, so its Buy button
-- isn't what plays it.
S.panelClosed = true
FL.UI.Render()
check(not FL.UI.Shown(), "the list closed")
local heard = #SOUNDS
MW.AH.Deliver("commodity", 103, { { price = 150, qty = 30 }, { price = 400, qty = 20 } }, true)
Advance(0.1)
check(FL.FlipIsReady(row), "answered: ready to buy")
check(#SOUNDS == heard + 1, "the flip sound, it waited (got " .. (#SOUNDS - heard) .. ")")
S.panelClosed = nil
check(S.flipReady == row, "a press buys it now")

-- a check that didn't wait: sent at once (a stack whose straight buy was turned down: a check, not the price)
row.live = nil
row.noDirect = true
S.flipReady = nil
Advance(2)
heard = #SOUNDS
FL.FlipDo(row)
check(S.checking and not S.checking.waited, "not busy: checked at once")
MW.AH.Deliver("commodity", 103, { { price = 150, qty = 30 } }, true)
Advance(0.1)
check(S.flipReady == row, "answered: ready")

-- the Buy button's walk down the list (buy all), busy: it waits too
row.live, S.flipReady, S.checking = nil, nil, nil
S.flipRun = true
ready = false
AHCALLS = {}
_G.MarketwrightFlips.buy:Click()
check(S.flipWant and S.flipWant.row == row, "the walk's check waits too")
check(not (S.msg and S.msg.text:find("Click again")), "no 'click again'")
-- busy past 20 seconds: dropped, with a message
Advance(21)
check(S.flipWant == nil, "busy for 20 seconds: dropped")
check(S.msg and S.msg.text == "The auction house stayed busy. Press again to check.", "says so (got " .. tostring(S.msg and S.msg.text) .. ")")
check(searches() == 0, "nothing sent")
-- leaving the auction house drops a wait
_G.MarketwrightFlips.buy:Click()
check(S.flipWant, "waiting again")
FireEvent("AUCTION_HOUSE_CLOSED")
Advance(0.3)
check(S.flipWant == nil, "left the house: dropped")

-- a buy can't wait: the game wants the press for it
FireEvent("AUCTION_HOUSE_SHOW") Advance(1.5)
S.flips = { rows = { row }, key = S.flips and S.flips.key }
row.done, row.gone = nil, nil
FL.FlipLive(row, "commodity", { { price = 150, qty = 30 } }, false, true)
ready = false
AHCALLS = {}
check(not Marketwright_FlipBuy(), "busy with a buy ready: the key does nothing")
check(S.flipWant == nil and #AHCALLS == 0, "no wait for a buy")

print(fails == 0 and "FLIP WAIT OK" or ("FLIP WAIT FAILS " .. fails))
