-- Vendor flips in Marketwright, with no Craftwright (moved from Craftwright on 6 Dec 2026: "let's move the vendor flip
-- options straight to MW ... vendorflipping should be off by default"). Off until turned on; then found from the scan,
-- checked and bought from the list beside the auction house, and sold at a vendor. And the order the house's turns go
-- in: the full scan first, then a press, then the background; another add-on's hold makes flips wait; the
-- sales-measuring rotation waits for flips.
dofile(TEST_ROOT .. "/stubs.lua")
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
Hammerprice = nil
C_ChatInfo = C_ChatInfo or {}
C_ChatInfo.RegisterAddonMessagePrefix = function() return true end
C_ChatInfo.SendAddonMessage = function() return 0 end
function IsInGuild() return false end
function hooksecurefunc(t, name, f)
  local orig = t[name]
  t[name] = function(...) local r = { orig(...) } f(...) return unpack(r) end
end
local SOUNDS = {}
function PlaySound(s) SOUNDS[#SOUNDS + 1] = s end
ITEMS[101] = { name = "Linen Cloth", icon = 8, stack = 20, sell = 100 }
ITEMS[103] = { name = "Iron Bar", icon = 7, stack = 20, sell = 200 }
ITEMS[201] = { name = "Ichor of Undeath", icon = 7, stack = 20, sell = 1 }
C_AuctionHouse = C_AuctionHouse or {}
C_AuctionHouse.GetItemKeyInfo = function(key) return { isCommodity = (ITEMS[key.itemID] and ITEMS[key.itemID].stack or 1) > 1 } end

for _, f in ipairs({ "Marketwright.lua", "Kit.lua", "AH.lua", "Inventory.lua", "Sync.lua", "Record.lua", "Demand.lua",
                     "Flips.lua", "Recipes.lua", "Crafters.lua", "History.lua", "Charts.lua", "FlipsPanel.lua", "Settings.lua" }) do
  assert(loadfile(MW_ROOT .. "/" .. f))("Marketwright", {})
end
check(not rawget(_G, "Craftwright") and not rawget(_G, "CraftwrightDB"), "no Craftwright here")
local MW = Marketwright
local FL = MW.Flips
FireEvent("ADDON_LOADED", "Marketwright")
MarketwrightDB.autoScan = false
MarketwrightDB.measure = false
local AH = MW.AH
AH.Ready = function() return true end
AH.Search = function(id) AHCALLS[#AHCALLS + 1] = { "search", id } return true end
AH.StartCommodityPurchase = function(id, n) AHCALLS[#AHCALLS + 1] = { "start", id, n } end
AH.ConfirmCommodityPurchase = function(id, n) AHCALLS[#AHCALLS + 1] = { "confirm", id, n } end
AH.CancelCommodityPurchase = function() AHCALLS[#AHCALLS + 1] = { "cancel" } end
local SWEEPS = 0
AH.Sweep = function() SWEEPS = SWEEPS + 1 return false end
AH.Sweeping = function() return nil end
FireEvent("PLAYER_LOGIN")
Advance(0.1)
local S = FL.S
local function searches(id)
  local n = 0
  for _, c in ipairs(AHCALLS) do if c[1] == "search" and (not id or c[2] == id) then n = n + 1 end end
  return n
end
local CHAT = {}
local realPrint = print
print = function(t, ...) if type(t) == "string" and t:find("Marketwright:", 1, true) then CHAT[#CHAT + 1] = t else realPrint(t, ...) end end

-- the scan: 40 linen under what a vendor pays (33s for 40, a vendor pays 40s)
local m = MW.I.Market()
local T0 = GetServerTime() - 600
m.prev = { t = T0, enc = "csv", veryLong = 4, data = "key,count,buyout,minBid,timeLeft,owner\n101,20,1500,0,4,\n101,20,1800,0,4," }
m.items = "101,75,40,90"
m.scanAt, m.auctions, m.itemCount = T0, 2, 1
MW.I.ResetItems()

-- off by default: nothing at the auction house, no list, no sweeps, no searches
check(FL.DB() and FL.DB().on == false and not FL.On() and not FL.FlipsOn(), "off by default")
check(FL.DB().flipMin == 100 and FL.DB().flipMinGear == 1000, "the minimums: 1s a stack, 10s a piece of gear")
check(MarketwrightDB.flipsCarried, "nothing to carry over: looked once, marked")
AHCALLS = {}
FireEvent("AUCTION_HOUSE_SHOW") Advance(10)
check(searches() == 0 and SWEEPS == 0, "off: no flip searches or sweeps (got " .. searches() .. ", " .. SWEEPS .. ")")
check(not (rawget(_G, "MarketwrightFlips") and MarketwrightFlips:IsShown()), "off: no list beside the auction house")
CHAT = {}
SlashCmdList.MARKETWRIGHT("flips")
check(table.concat(CHAT, "\n"):find("vendor flips are off", 1, true), "/mw flips says they're off")
check(not Marketwright_FlipBuy(), "off: the key does nothing")
-- flips off, measuring sales on (as it is by default): the sweeps still go, and nothing is bought or listed
MarketwrightDB.measure = nil
SWEEPS = 0
Advance(2)
check(SWEEPS > 0, "flips off, measuring on: sweeps for the data (got " .. SWEEPS .. ")")
check(not FL.FlipsOn() and not (rawget(_G, "MarketwrightFlips") and MarketwrightFlips:IsShown()), "and flips stay off")
MarketwrightDB.measure = false
SWEEPS = 0
Advance(2)
check(SWEEPS == 0, "both off: no sweeps (got " .. SWEEPS .. ")")

-- on
CHAT = {}
SlashCmdList.MARKETWRIGHT("flips on")
check(FL.On() and FL.DB().on == true, "/mw flips on")
check(table.concat(CHAT, "\n"):find("vendor flips: on (stacks 1s, gear 10s each)", 1, true), "says so (got " .. table.concat(CHAT, " | ") .. ")")
Advance(0.5)
local pf = rawget(_G, "MarketwrightFlips")
check(pf and pf:IsShown(), "the list beside the auction house")
local linen
for _, r in ipairs(S.flips and S.flips.rows or {}) do if r.id == 101 then linen = r end end
check(linen and linen.n == 40 and linen.profit == 700, "linen: 40 under, +7s")
-- names, not numbers
local names = {}
for _, fs in ipairs(FONTSTRINGS) do
  local o, inside = fs, false
  while o do if o == pf then inside = true break end o = rawget(o, "parent") end
  if inside and fs:IsVisible() and fs.text then names[#names + 1] = fs.text end
end
local all = table.concat(names, " | ")
check(all:find("Linen Cloth", 1, true) and not all:find("Item 101", 1, true), "the row says Linen Cloth (got " .. all .. ")")
check(not all:find("...", 1, true), "nothing cut short")

-- the Buy button: a check, then the price asked by itself, paid, bought
S.flipAuto = { [101] = GetTime() }   -- the row's own check not due: what's tested is the press
AHCALLS = {}
pf.buy:Click()
check(searches(101) == 1, "Buy: checks linen first")
AH.Deliver("commodity", 101, { { price = 75, qty = 20 }, { price = 90, qty = 20 } }, true)
Advance(0.1)
check(AHCALLS[#AHCALLS][1] == "start" and AHCALLS[#AHCALLS][3] == 40, "and asks the price of 40 straight after")
FireEvent("COMMODITY_PRICE_UPDATED", 82.5, 3300) Advance(0.5)
check(AHCALLS[#AHCALLS][1] == "confirm", "paid: under what a vendor pays")
FireEvent("COMMODITY_PURCHASE_SUCCEEDED") Advance(0.1)
check(linen.done and FL.DB().flipBook.life.bought == 40 and FL.DB().flipBook.life.paid == 3300, "bought 40 for 33s, in the book")
check(S.msg and S.msg.text == "Bought 40 Linen Cloth: +7s at a vendor", "said (got " .. tostring(S.msg and S.msg.text) .. ")")

-- the full scan goes first: nothing of ours in the background, and a press waits until it's asked for
local scanDue = true
local ScanFirst0 = MW.ScanFirst
MW.ScanFirst = function() return scanDue end
MW.S.asked = nil
FL.FlipWatchList = function() return { 103 } end
S.watch = nil
ITEMS[103].sell = 200
FL.SellPrice(103)
AHCALLS = {}
local sw0 = SWEEPS
Advance(5)
check(searches() == 0 and SWEEPS == sw0, "a full scan due: no watch searches, no sweeps (got " .. searches() .. ", " .. (SWEEPS - sw0) .. ")")
check(FL.UI.WatchStatus().text == "Full scan first", "the line says so (got " .. FL.UI.WatchStatus().text .. ")")
local bars = { kind = "flip", id = 103, sell = 200, low = 150, n = 30, cost = 4500, profit = 1500, ord = 1, t = MW.I.Now(), src = "scan", noDirect = true }
table.insert(S.flips.rows, 1, bars)
FL.FlipDo(bars)
check(S.flipWant and S.flipWant.row == bars and searches() == 0, "a press while it's due: waits")
MW.S.asked = GetTime()   -- the scan asked for: the press goes
Advance(0.3)
check(searches(103) == 1 and not S.flipWant, "the scan asked: the press goes (got " .. searches(103) .. ")")
AH.Deliver("commodity", 103, { { price = 150, qty = 30 } }, true)
Advance(0.1)
check(FL.FlipIsReady(bars), "checked: ready")
AHCALLS = {}
Advance(5)
check(searches() == 0, "the scan's list still out: still nothing in the background")
scanDue = false
Advance(5)
check(searches(103) >= 1, "the scan in: the watch goes again (got " .. searches(103) .. ")")
MW.ScanFirst = ScanFirst0
MW.S.asked = nil

-- another add-on holds the house (Craftwright says so while something you pressed for there is out)
FL.Hold("Craftwright", true)
AHCALLS = {}
Advance(3)
check(searches() == 0, "held: no watch searches")
check(FL.UI.WatchStatus().text == "Watching 1, waiting for Craftwright", "the line says why (got " .. FL.UI.WatchStatus().text .. ")")
bars.live, bars.gone, bars.done = nil, nil, nil
S.flipReady = nil
FL.FlipDo(bars)
check(searches() == 0 and S.flipWant and S.msg.text:find("next, when the auction house is free", 1, true),
  "held: a press waits its turn, and says so (got " .. tostring(S.msg.text) .. ")")
local fn = FL.FlipNext()
check(fn and not fn.can and fn.why == "Craftwright", "the Buy button: dim, waiting on Craftwright")
Advance(6)
check(not FL.Held(), "not said again for 5 seconds: it lapses")
check(searches(103) >= 1 and not S.flipWant, "the waiting press went by itself once it lapsed")
check(searches() >= 1, "and the watch goes again")
S.checking = nil   -- (that press's check: not answered here)
-- a hold for its background work (prices searched when the house opens): the watch waits, a press doesn't
FL.Hold("Craftwright", true, true)
AHCALLS = {}
Advance(3)
check(searches() == 0, "background hold: no watch searches")
bars.live, bars.noDirect, S.flipReady = nil, true, nil
FL.FlipDo(bars)
check(searches(103) == 1, "background hold: a press still goes")
AH.Deliver("commodity", 103, { { price = 150, qty = 30 } }, true)
Advance(0.1)
FL.CancelPurchase()   -- its price, asked straight after the check: not paid
FL.Hold("Craftwright", false, true)

-- the sales-measuring rotation waits for flips
MarketwrightDB.measure = true
MW.Demand.Want("test", { 201 })
S.flipWant = { row = bars, at = GetTime() }
AH.Ready = function() return false end   -- the press waits for the house, and so does everything else
Advance(1)
AH.Ready = function() return true end
S.flipHot = { [103] = GetTime() }   -- a sweep's find waiting to be checked
local fw = S.flipWant
S.flipWant = nil
check(FL.Waiting(), "a sweep's find waiting: flips are waiting")
AHCALLS = {}
MW.Demand.Pump()
check(searches(201) == 0, "measuring waits while a flip find waits to be checked")
S.flipHot = nil
S.flipWant = fw
MW.Demand.Pump()
check(searches(201) == 0, "and while a press waits")
S.flipWant = nil
S.flips.rows = {}
FL.FlipWatchList = function() return {} end
S.watch = nil
for _ = 1, 20 do MW.Demand.Pump() end
check(searches(201) == 1, "nothing of flips waiting: it measures (got " .. searches(201) .. ")")
MarketwrightDB.measure = false

-- at a vendor: the flips bought are sold with one button, Craftwright or not
FireEvent("AUCTION_HOUSE_CLOSED") Advance(0.1)
check(not pf:IsShown(), "away from the auction house: no list")
AddItem(101, 40)
local use = C_Container.UseContainerItem
C_Container.UseContainerItem = function(b, sl)
  local e = BAGS[b][sl]
  if e and S.merchant then MONEY = MONEY + ITEMS[e.itemID].sell * e.stackCount end
  use(b, sl)
  C_Timer.After(0.05, function() FireEvent("BAG_UPDATE_DELAYED") end)
end
FireEvent("MERCHANT_SHOW") Advance(0.1)
local sf = rawget(_G, "MarketwrightFlipSell")
check(sf and sf:IsShown() and sf.button.text.text == "Sell 40 vendor flips", "beside the vendor: Sell 40 vendor flips (got "
  .. tostring(sf and sf.button.text.text) .. ")")
sf.button:Click()
Advance(2)
check(CountBags(101) == 0 and FL.DB().flipBook.life.sold == 40 and FL.FlipMade(FL.DB().flipBook.life) == 700, "sold: +7s made")
FireEvent("MERCHANT_CLOSED") Advance(0.1)
check(not sf:IsShown(), "the vendor closed: gone")

-- off again: nothing at the auction house
SlashCmdList.MARKETWRIGHT("flips off")
FireEvent("AUCTION_HOUSE_SHOW") Advance(0.5)
AHCALLS = {}
FL.FlipWatchList = function() return { 103 } end
Advance(10)
check(searches() == 0 and not pf:IsShown(), "off: nothing searched, no list")
-- Marketwright off: nothing either, flips on or not
SlashCmdList.MARKETWRIGHT("flips on")
SlashCmdList.MARKETWRIGHT("off")
AHCALLS = {}
Advance(10)
check(searches() == 0 and not FL.On(), "Marketwright off: no flips")
SlashCmdList.MARKETWRIGHT("on")

-- a check waiting: the sweep's next page waits for it (MW.AH.SweepMore reads F.CheckDue)
FireEvent("AUCTION_HOUSE_SHOW") Advance(0.5)
S.flips = { rows = { { kind = "flip", id = 103, sell = 200, low = 150, n = 30, cost = 4500, profit = 1500, ord = 1 } },
            count = 1, total = 1500, key = FL.FlipKey() }
S.flipAuto, S.flipHot = {}, {}
check(FL.CheckDue(), "a row not checked: a check is due")
S.flipAuto[103] = GetTime()
check(not FL.CheckDue(), "checked just now: none due")
S.flipHot[104] = GetTime()
check(FL.CheckDue(), "a sweep's find: due")
S.flipHot = {}
SlashCmdList.MARKETWRIGHT("flips off")
check(not FL.CheckDue(), "flips off: never")
check(FL.SweepHold() == nil, "flips off: a sweep never waits for them")
SlashCmdList.MARKETWRIGHT("flips on")
-- what a sweep's next page waits for: anything of ours out, one ready to buy, one due its check
S.flips = { rows = { { kind = "flip", id = 103, sell = 200, low = 150, n = 30, cost = 4500, profit = 1500, ord = 1 } },
            count = 1, total = 1500, key = FL.FlipKey() }
S.flipAuto, S.flipHot = { [103] = GetTime() }, {}
check(FL.SweepHold() == nil, "nothing waiting: the sweep goes on")
for _, k in ipairs({ "checking", "quote", "flipBuy", "flipWant" }) do
  S[k] = { at = GetTime() }
  check(FL.SweepHold() == "a check or buy of ours", "waits while ours is out: " .. k)
  S[k] = nil
end
S.flips.rows[1].live = { at = GetTime(), n = 30, kind = "commodity" }
check(FL.SweepHold() == "a flip ready to buy", "waits while one's ready for your press (got " .. tostring(FL.SweepHold()) .. ")")
S.flips.rows[1].live = nil
S.flipAuto = {}
check(FL.SweepHold() == "a flip's check", "waits while one's due its check")

-- a check held up past F.WAIT_LOG: the log says by what, once, and when it went
S.flipAuto, S.flipHot, S.waitFrom, S.waitLogged = {}, {}, nil, nil
S.watch = nil
AHCALLS = {}
local function logHas(pat, from) for i = from + 1, #MarketwrightDB.log do if MarketwrightDB.log[i]:find(pat, 1, true) then return true end end end
local l0 = #MarketwrightDB.log
FL.Hold("Craftwright", true)
for _ = 1, 8 do Advance(1) FL.Hold("Craftwright", true) end
check(searches(103) == 0, "held: not checked")
check(logHas("has waited", l0) and logHas("Craftwright is using the auction house", l0), "the log says what held it")
local said = 0
for i = l0 + 1, #MarketwrightDB.log do if MarketwrightDB.log[i]:find("has waited", 1, true) then said = said + 1 end end
check(said == 1, "once a wait (got " .. said .. ")")
FL.Hold("Craftwright", false)
Advance(2)
check(searches(103) == 1 and logHas("the check went after", l0), "let go: checked, and the log says so")

-- a gear check that comes back empty says what it expected and what it saw
local gear = { kind = "flip", id = 103, sell = 200, low = 150, n = 1, cost = 150, profit = 50 }
local lsg = { { price = 900, qty = 1, auctionID = 7 } }
lsg.bidOnly = 2
local logN = #MarketwrightDB.log
FL.FlipLive(gear, "item", lsg, false, true)
local line = MarketwrightDB.log[#MarketwrightDB.log] or ""
check(#MarketwrightDB.log > logN and line:find("flip gone: ") and line:find("1 with a buyout") and line:find("2 bid only"),
  "a gear check with none: logged (got " .. line .. ")")

-- the key
check(type(BINDING_NAME_MARKETWRIGHT_FLIPBUY) == "string" and type(Marketwright_FlipBuy) == "function", "the Buy key, named")
print = realPrint
print(fails == 0 and "MW FLIPS OK" or ("MW FLIPS FAILS " .. fails))
