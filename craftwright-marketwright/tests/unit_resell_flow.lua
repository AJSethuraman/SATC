-- Resell from end to end: a sweep sees a stackable far under its usual price, it's searched, the plan goes on the flips
-- panel under Resell with the sound and a chat line, and Buy gets the game's price and pays on a click, never dearer
-- than the search found. Vendor flips stay off throughout: resell works on its own.
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[201] = { name = "Example Herb", icon = 8, stack = 20, sell = 10 }
ITEMS[202] = { name = "Slow Herb", icon = 8, stack = 20, sell = 10 }
ITEMS[203] = { name = "Ore", icon = 8, stack = 20, sell = 10 }
ITEMS[204] = { name = "Ring", icon = 8, stack = 1, sell = 10 }
ITEMS[205] = { name = "New Cloth", icon = 8, stack = 20, sell = 10 }
ITEMS[206] = { name = "Big Herb", icon = 8, stack = 20, sell = 10 }
ITEMS[207] = { name = "My Herb", icon = 8, stack = 20, sell = 10 }
ITEMS[208] = { name = "Ring Two", icon = 8, stack = 1, sell = 10 }
local SOUNDS = {}
function PlaySound(s) SOUNDS[#SOUNDS + 1] = s return true, 1 end
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
CraftwrightDB.autoRefresh = false
FireEvent("PLAYER_LOGIN") Advance(0.1)
local MW = Marketwright
local FL, R = MW.Flips, MW.Resell
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end

-- what the Forge and the history say: usually 50s for two weeks; the herb sells 40 a day, the slow one 2
local USUAL = { [201] = { 5000, 14 }, [202] = { 5000, 14 }, [203] = { 5000, 3 }, [204] = { 5000, 14 } }
MW.History.Get = function(id) local u = USUAL[id] if u then return u[1], nil, nil, u[2], "forge" end end
local SOLD = { [201] = { 40, 18 }, [202] = { 2, 18 }, [203] = { 40, 18 }, [204] = { 40, 18 } }
MW.ForgeSold = function(id) local s = SOLD[id] if s then return s[1], s[2], 0 end return nil, 0 end
-- and the highest price that really sold in the last day: 50s
local PAID = { [201] = 5000, [202] = 5000, [203] = 5000, [204] = 5000, [205] = 5000, [206] = 5000, [207] = 5000, [208] = 5000 }
MW.ForgePaid = function(id) return PAID[id] end
local DAYS = {}
MW.ForgeDays = function(id) return DAYS[id] end
C_AuctionHouse = C_AuctionHouse or {}
C_AuctionHouse.GetItemKeyInfo = function() return { isCommodity = true } end
C_AuctionHouse.SupportsCopperValues = function() return true end   -- commodities priced to the copper
local SAID = {}
local say = FL.Say
FL.Say = function(msg) SAID[#SAID + 1] = msg say(msg) end

-- off by default: nothing searched
check(FL.DB().resell == false and not R.On(), "resell is off until turned on")
SlashCmdList.MARKETWRIGHT("resell on")
check(R.On() and not FL.FlipsOn(), "/mw resell on: on, vendor flips still off")

FireEvent("AUCTION_HOUSE_SHOW") Advance(1)
local function key(id) return { itemID = id, itemLevel = 0, itemSuffix = 0 } end
-- a page of a sweep of ours (you browsing would hold our searches a few seconds)
local sweeping
local realSweeping = MW.AH.Sweeping
MW.AH.Sweeping = function() if sweeping then return sweeping end return realSweeping() end
local function browse(list)
  local p = {}
  for i, e in ipairs(list) do p[i] = { itemKey = key(e[1]), minPrice = e[2], totalQuantity = e[3] } end
  sweeping = GetTime()
  MW.NoteBrowse(p)
  sweeping = nil
end

-- the first sweep only notes each lowest: nothing to compare it with yet
AHCALLS = {}
browse({ { 201, 5000, 250 }, { 202, 4800, 250 }, { 204, 5000, 3 } })
check(next(R.S.hot) == nil and R.S.low[201] == 5000, "a first look: noted, nothing searched")
-- the next: the herb's lowest down from 50s to 20s; the slow herb's from 48s to 46s, too little to relist under
browse({ { 201, 2000, 250 }, { 202, 4600, 250 }, { 204, 2000, 3 } })
check(R.S.hot[201] and not R.S.hot[202], "only the herb goes to be searched")
check(not R.S.hot[204], "not one to a bag slot: only stacks are resold")
Advance(2)
check(AHCALLS[1] and AHCALLS[1][1] == "search" and AHCALLS[1][2] == 201, "searched next, with flips off (got "
  .. tostring(AHCALLS[1] and AHCALLS[1][2]) .. ")")
check(not R.S.hot[201], "and off the waiting list")
-- a second look soon after doesn't search it again
browse({ { 201, 2000, 250 } })
check(not R.S.hot[201], "not again within 2 minutes")

-- the search: 20 at 20s, 30 at 45s, 200 at 50s
SOUNDS, SAID = {}, {}
MW.AH.Deliver("commodity", 201, { { price = 2000, qty = 20 }, { price = 4500, qty = 30 }, { price = 5000, qty = 200 } }, true)
Advance(0.5)
local row = R.Row(201)
check(row and row.kind == "resell" and row.n == 20 and row.cost == 40000 and row.profit == 45480, "a resell: 20 for 4g, +4g 54s 80c (got "
  .. tostring(row and row.profit) .. ")")
check(row and FL.FlipIsReady(row) and FL.S.flipReady == row, "ready, and what Buy does")
check(#SOUNDS == 1, "the flip sound (got " .. #SOUNDS .. ")")
check(SAID[1] and SAID[1]:find("20 Example Herb at 20s, usually 50s", 1, true) and SAID[1]:find("Relist at 44s 99c for +4g 54s.", 1, true),
  "the chat line (got " .. tostring(SAID[1]) .. ")")

-- the panel: open, titled Resell, a Resell heading and the row
FL.UI.Render() Advance(0.1)
check(FL.UI.Shown(), "the panel shows with only resell on")
local function visible() local t = {} for _, fs in ipairs(FONTSTRINGS) do if fs:IsVisible() and fs.text then t[#t + 1] = fs.text end end return table.concat(t, " | ") end
local txt = visible()
check(txt:find("Example Herb", 1, true) and txt:find("+4g 54s", 1, true), "the row's name and profit (got " .. txt .. ")")
check(select(2, txt:gsub("Resell", "")) >= 2, "the title and the heading say Resell")
check(txt:find("Buy 20 Example Herb", 1, true), "the Buy button says what it buys")
check(txt:find("Relist at 44s 99c: +4g 54s.", 1, true), "and the relist under it")
check(txt:find("1 resell  ", 1, true) and not txt:find("click to buy all", 1, true), "the sum says resell, and no buying them all")

local cut = false
for _, fs in ipairs(FONTSTRINGS) do if fs:IsVisible() and fs.text and fs.text:find("%.%.%.$") then cut = true print("  cut: " .. fs.text) end end
check(not cut, "nothing cut short")

-- the tooltip: a label and a figure a line
local tips = R.TipLines(row)
local function tipHas(l, r) for _, x in ipairs(tips) do if x[1] == l and x[2] == r then return true end end return false end
check(tipHas("Usual", "50s") and tipHas("History", "14 days") and tipHas("Sells a day", "40") and tipHas("Watched", "18 h"),
  "usual, days of history, sales a day, hours watched")
check(tipHas("35s and under", "20") and tipHas("35s to 40s", "0") and tipHas("40s to 45s", "30") and tipHas("45s to 50s", "200")
  and tipHas("50s to 55s", "0") and tipHas("55s to 60s", "0"), "what's listed, in bands of the usual price every 10%")
local tones = {}
for _, x in ipairs(tips) do tones[x[1]] = x[3] or "-" end
check(tones["35s and under"] == "good" and tones["40s to 45s"] == "warn" and tones["35s to 40s"] == "-" and tones["45s to 50s"] == "-",
  "the band bought from in green, the 45s seller's band in yellow, the rest plain")
check(tipHas("Buy 20", "4g") and tipHas("Relist at", "44s 99c") and tipHas("Profit", "+4g 54s"), "the buy, the relist, the profit")
check(tipHas("Return", "114%") and tipHas("Days to sell", "0.5"), "the return on the gold, and days to sell")
local tipText = {} for _, x in ipairs(tips) do tipText[#tipText + 1] = x[1] .. "=" .. x[2] end
local plain = true
for _, x in ipairs(tips) do if x[3] == "warn" and x[1] ~= "40s to 45s" then plain = false end end
check(plain, "nothing in yellow but the seller's band: the history is all good")
check(tipHas("From", "sellers not known") and tipHas("Next up at 45s", "30, sellers not known"), "the sellers, not known until the game names them")
check(tipHas("Sold up to", "50s, last day") and tones["Sold up to"] == "-", "what really sold in the last day: plain under it")
check(#tips == 18, "nothing more: no Last 2 days, no Listed vs yesterday, no Cheaper than yours (got " .. table.concat(tipText, ", ") .. ")")

-- right-click the row: the item's page on its last 3 days (price and how many are listed), nothing bought
local rowBtn
for _, f in ipairs(ALLFRAMES) do if f.row == row and f:GetScript("OnClick") then rowBtn = f end end
local realShow, opened = MW.Charts.Show, nil
MW.Charts.Show = function(id, o, mode) opened = { id, mode } end
AHCALLS = {}
rowBtn:GetScript("OnClick")(rowBtn, "RightButton")
check(opened and opened[1] == 201 and opened[2] == "days" and #AHCALLS == 0, "right-click: the herb's last 3 days, nothing asked of the game")
MW.Charts.Show = realShow

-- seen again: no second chat line, no second sound for the same count
SOUNDS, SAID = {}, {}
MW.AH.Deliver("commodity", 201, { { price = 2000, qty = 20 }, { price = 4500, qty = 30 }, { price = 5000, qty = 200 } }, true)
Advance(1.1)
check(#SAID == 0, "one chat line an item in 30 minutes (got " .. #SAID .. ")")

-- Buy: the game's price, never paid by itself
local ready = FL.Action()
check(ready and ready.sub:find("Relist at 44s 99c: +4g 54s", 1, true), "ready: it says the relist and the profit (got "
  .. tostring(ready and ready.sub) .. ")")
AHCALLS = {}
FL.Press(false) Advance(0.1)
check(AHCALLS[1] and AHCALLS[1][1] == "start" and AHCALLS[1][2] == 201 and AHCALLS[1][3] == 20, "Buy asks the game's price for 20")
FireEvent("COMMODITY_PRICE_UPDATED", 2000, 40000) Advance(1)
local confirmed = false
for _, c in ipairs(AHCALLS) do if c[1] == "confirm" then confirmed = true end end
check(not confirmed, "a resell isn't paid by itself")
local a = FL.Action()
check(a and a.kind == "confirm" and a.sub:find("Relist at 44s 99c", 1, true) and a.key == false, "a click pays: it says the relist")
FL.S.msg = { text = "an older message", tone = "dim", untilT = GetTime() + 10 }   -- the price to pay goes over it
FL.UI.Render()
check(visible():find("Pay 4g: 20 Example Herb", 1, true) and visible():find("Relist at 44s 99c: +4g 54s. Click to buy.", 1, true),
  "the panel shows the price to pay and the relist (got " .. visible() .. ")")
FL.Press(true)
confirmed = false
for _, c in ipairs(AHCALLS) do if c[1] == "confirm" then confirmed = true end end
check(not confirmed, "the key doesn't pay")
a.run() Advance(0.1)
check(AHCALLS[#AHCALLS][1] == "confirm", "the click pays")
FireEvent("COMMODITY_PURCHASE_SUCCEEDED") Advance(0.1)
check(row.done and row.got == 20 and row.spent == 40000, "bought")
local b = FL.DB().resellBought
check(b and b[1] and b[1].id == 201 and b[1].n == 20 and b[1].paid == 40000 and b[1].relist == 4499, "kept with the relist price")
check(FL.FlipBook().life.bought == 0, "not counted as a vendor flip")
check(FL.S.msg and FL.S.msg.text:find("to relist at 44s 99c", 1, true), "it says so (got " .. tostring(FL.S.msg and FL.S.msg.text) .. ")")

-- a little dearer when the price comes: still bought while it makes your least
R.Clear()
MW.AH.Deliver("commodity", 201, { { price = 2000, qty = 20 }, { price = 4500, qty = 30 } }, true)
Advance(0.5)
row = R.Row(201)
AHCALLS = {}
FL.Press(false) Advance(0.1)
FireEvent("COMMODITY_PRICE_UPDATED", 2001, 40020) Advance(0.5)
check(FL.S.quote and FL.S.quote.total == 40020, "1c each dearer: still to pay")
a = FL.Action()
check(a and a.kind == "confirm" and a.sub:find("+4g 54s", 1, true), "for what it makes now (got " .. tostring(a and a.sub) .. ")")
FL.CancelPurchase()
-- dearer than leaves your least: not bought (it makes 4g 54s 80c at 4g; at 7g 54s 81c it makes 99s 99c)
R.Clear()
MW.AH.Deliver("commodity", 201, { { price = 2000, qty = 20 }, { price = 4500, qty = 30 } }, true)
Advance(0.5)
row = R.Row(201)
AHCALLS = {}
FL.Press(false) Advance(0.1)
FireEvent("COMMODITY_PRICE_UPDATED", 3774, 75481) Advance(0.5)
check(FL.S.quote == nil and FL.S.msg and FL.S.msg.text:find("makes under 1g", 1, true), "1c under your least: not bought (got "
  .. tostring(FL.S.msg and FL.S.msg.text) .. ")")
R.Clear()
MW.AH.Deliver("commodity", 201, { { price = 2000, qty = 20 }, { price = 4500, qty = 30 } }, true)
Advance(0.5)
FL.Press(false) Advance(0.1)
FireEvent("COMMODITY_PRICE_UPDATED", 3774, 75480) Advance(0.5)
check(FL.S.quote and FL.S.quote.total == 75480, "exactly your least: still to pay")
FL.CancelPurchase()

-- dearer when the price comes: not bought
R.Clear()
MW.AH.Deliver("commodity", 201, { { price = 2000, qty = 20 }, { price = 4500, qty = 30 } }, true)
Advance(0.5)
row = R.Row(201)
check(row and FL.FlipIsReady(row), "ready again")
AHCALLS = {}
FL.Press(false) Advance(0.1)
FireEvent("COMMODITY_PRICE_UPDATED", 4000, 80000) Advance(0.5)
local cancelled = false
for _, c in ipairs(AHCALLS) do if c[1] == "cancel" then cancelled = true end end
check(cancelled and FL.S.quote == nil and not row.live, "dearer than the search found: not bought, checked again on a press")
-- the press: a check, and when it's still there, the price asked straight away
AHCALLS = {}
FL.Press(false) Advance(0.1)
check(AHCALLS[1] and AHCALLS[1][1] == "search" and AHCALLS[1][2] == 201, "a press checks it first")
MW.AH.Deliver("commodity", 201, { { price = 2000, qty = 20 }, { price = 4500, qty = 30 } }, true)
Advance(0.1)
check(AHCALLS[2] and AHCALLS[2][1] == "start" and AHCALLS[2][3] == 20, "still there: its price asked at once (got "
  .. tostring(AHCALLS[2] and AHCALLS[2][1]) .. ")")
FL.CancelPurchase()

-- a check that finds them gone: off the panel's buys
FL.FlipCheck(row) Advance(0.1)
MW.AH.Deliver("commodity", 201, { { price = 4800, qty = 100 } }, true)
Advance(0.5)
check(row.gone and FL.S.flipReady ~= row, "gone when none are cheap now")
-- back cheap within half an hour: the sound may play again, the chat line doesn't
SAID = {}
MW.AH.Deliver("commodity", 201, { { price = 2000, qty = 20 }, { price = 4500, qty = 30 } }, true)
Advance(0.5)
check(FL.FlipIsReady(row) and #SAID == 0, "ready again, no second chat line (got " .. #SAID .. ")")

-- a vendor flip ready to buy keeps Buy: a resell found meanwhile waits behind it
local vendor = { kind = "flip", id = 999, sell = 10, n = 1, cost = 1, profit = 9,
                 live = { at = GetTime(), kind = "commodity", n = 1, cost = 1, ladder = { { price = 1, qty = 1 } }, auctions = {} } }
FL.S.flipReady = vendor
R.Clear()
MW.AH.Deliver("commodity", 201, { { price = 2000, qty = 20 }, { price = 4500, qty = 30 } }, true)
Advance(0.5)
check(R.Row(201) and FL.FlipIsReady(R.Row(201)) and FL.S.flipReady == vendor, "the vendor flip stays first")
FL.S.flipReady = nil
R.Clear()

-- history only informs: a slow seller with 3 days of history and supply up on yesterday is searched and shown, the
-- thin parts in yellow. The owner, 8 Dec 2026: "history is important but should not make decisions for us".
USUAL[203], SOLD[203] = { 5000, 3 }, { 2, 4 }
DAYS[203] = { { 100, 5000, 200 }, { 101, 5000, 240 } }
browse({ { 203, 5000, 250 } })
browse({ { 203, 2000, 250 } })
check(R.S.hot[203], "slow, new, and more listed: still searched")
R.S.hot[203] = nil
MW.AH.Deliver("commodity", 203, { { price = 2000, qty = 20 }, { price = 4500, qty = 30 } }, true)
Advance(0.5)
local slow = R.Row(203)
local st = slow and R.TipLines(slow) or {}
local stone = {}
for _, x in ipairs(st) do stone[x[1]] = { x[2], x[3] } end
check(slow and slow.n == 20 and FL.FlipIsReady(slow), "on the panel to buy (got " .. tostring(slow and slow.n) .. ")")
check(stone["History"] and stone["History"][1] == "3 days" and stone["History"][2] == "warn", "3 days of history, in yellow")
check(stone["Sells a day"] and stone["Sells a day"][1] == "2" and stone["Sells a day"][2] == "warn", "2 a day, in yellow")
check(stone["Watched"] and stone["Watched"][1] == "4 h" and stone["Watched"][2] == "warn", "4 hours watched, in yellow")
check(stone["Listed vs yesterday"] and stone["Listed vs yesterday"][1] == "+20%" and stone["Listed vs yesterday"][2] == "warn",
  "20% more listed than yesterday, in yellow")
-- the Forge's hours: sales in only one hour of the week read as a burst, in yellow
local HOURS = {}
for k = 1, 168 do HOURS[k] = 0 end
HOURS[150] = 9.8
local realHours, realCover = MW.ForgeHours, MW.ForgeCover
MW.ForgeHours = function(id) if id == 203 then return 36000, HOURS, 11 end end
MW.ForgeCover = nil
local function hoursLine()
  R.Clear()
  MW.AH.Deliver("commodity", 203, { { price = 2000, qty = 20 }, { price = 4500, qty = 30 } }, true)
  Advance(0.5)
  for _, x in ipairs(R.Row(203) and R.TipLines(R.Row(203)) or {}) do if x[1] == "Hours with sales" then return x[2], x[3] end end
end
local hv, ht = hoursLine()
check(hv == "1 of 168" and ht == "warn", "sales in 1 hour of 168: in yellow (got " .. tostring(hv) .. ")")
-- only the hours the Forge watched count (its cover: 0 unwatched)
local MARKS = {}
for k = 1, 168 do MARKS[k] = k > 120 and 2 or 0 end
MW.ForgeCover = function() return 36000, MARKS end
hv, ht = hoursLine()
check(hv == "1 of 48" and ht == "warn", "of the 48 hours watched (got " .. tostring(hv) .. ")")
-- two hours: still a burst; three: plain
HOURS[140] = 1
hv, ht = hoursLine()
check(hv == "2 of 48" and ht == "warn", "2 hours: a burst")
HOURS[130] = 1
hv, ht = hoursLine()
check(hv == "3 of 48" and ht == nil, "3 hours: plain (got " .. tostring(ht) .. ")")
-- a sale in an hour nobody watched isn't counted
HOURS[10] = 5
hv = hoursLine()
check(hv == "3 of 48", "an unwatched hour's sales left out (got " .. tostring(hv) .. ")")
-- an hour with only a long gap between scans is not one it watched: the Forge puts none of that gap's sales in it
for k = 1, 60 do MARKS[k] = 1 end
hv = hoursLine()
check(hv == "3 of 48", "hours with only a long gap between scans: not watched (got " .. tostring(hv) .. ")")
-- with the seconds of each hour read as they went (MW.ForgeWatched): an hour with any is watched, the item's searches too
local realWatched = MW.ForgeWatched
local SECS = {}
for k = 1, 168 do SECS[k] = (k > 140 or k == 10) and 600 or 0 end   -- 28 hours, and hour 10: searched, its 5 sold seen
MW.ForgeWatched = function(id) if id == 203 then return 36000, SECS end end
hv = hoursLine()
check(hv == "2 of 29", "by the seconds watched, not the marks (got " .. tostring(hv) .. ")")
MW.ForgeWatched = realWatched
MW.ForgeHours, MW.ForgeCover = realHours, realCover
-- up 10% or less, or down: shown plain
DAYS[203] = { { 100, 5000, 200 }, { 101, 5000, 220 } }
check(R.Supply(203) == 10 and not R.SupplyUp(10) and R.SupplyUp(11), "up 10% is plain, 11% yellow")
DAYS[203] = { { 100, 5000, 200 }, { 101, 5000, 150 } }
check(R.Supply(203) == -25, "down a quarter: -25")
-- sales the Forge doesn't know: said so, in yellow
SOLD[203] = nil
R.Clear()
MW.AH.Deliver("commodity", 203, { { price = 2000, qty = 20 }, { price = 4500, qty = 30 } }, true)
Advance(0.5)
st = R.Row(203) and R.TipLines(R.Row(203)) or {}
local unknown
for _, x in ipairs(st) do if x[1] == "Sells a day" then unknown = x[2] == "not known" and x[3] == "warn" end end
check(R.Row(203) and unknown, "sales not known: on the panel, and said so in yellow")
-- what it really sold at lately: not known, on the panel, said so in yellow
PAID[203] = nil
R.Clear()
MW.AH.Deliver("commodity", 203, { { price = 2000, qty = 20 }, { price = 4500, qty = 30 } }, true)
Advance(0.5)
local function line(row, l) for _, x in ipairs(row and R.TipLines(row) or {}) do if x[1] == l then return x[2], x[3] end end end
local v, tone = line(R.Row(203), "Sold up to")
check(R.Row(203) and R.Row(203).plan and v == "not known" and tone == "warn", "not known: on the panel, and said so in yellow")
-- sold up to 40s: relisted at 44s at most (10% over), so 44s 99c under the next seller's 45s is no resell. The owner,
-- 10 Dec 2026, of the most paid as a cap: "maybe aggressive, but maybe within a small margin"
PAID[203] = 4000
R.Clear()
MW.AH.Deliver("commodity", 203, { { price = 2000, qty = 20 }, { price = 4500, qty = 30 } }, true)
Advance(0.5)
check(not (R.Row(203) and R.Row(203).plan), "sold up to 40s: 44s 99c is over 44s, no resell")
-- sold up to 41s: up to 45s 10c, so 44s 99c is on the panel, over what sold and the line in yellow
PAID[203] = 4100
R.Clear()
MW.AH.Deliver("commodity", 203, { { price = 2000, qty = 20 }, { price = 4500, qty = 30 } }, true)
Advance(0.5)
v, tone = line(R.Row(203), "Sold up to")
check(R.Row(203) and R.Row(203).plan and R.Row(203).plan.relist == 4499 and v == "41s, last day" and tone == "warn",
  "relisted within 10% over what sold: shown, at 44s 99c, and the line in yellow (got " .. tostring(v) .. ")")
-- relisted over the usual price: in yellow (it sold up to 60s in the last day)
PAID[203] = 6000
R.Clear()
MW.AH.Deliver("commodity", 203, { { price = 2000, qty = 20 }, { price = 5800, qty = 30 } }, true)
Advance(0.5)
st = R.Row(203) and R.TipLines(R.Row(203)) or {}
local over
for _, x in ipairs(st) do if x[1] == "Relist at" then over = x[2] == "57s 99c" and x[3] == "warn" end end
check(over, "relisted at 57s 99c, over the usual 50s: in yellow")
PAID[203] = 5000
USUAL[203], SOLD[203], DAYS[203] = { 5000, 3 }, { 40, 18 }, nil
R.Clear()
-- with no usual price, what the Forge's last two days say is used
USUAL[205] = nil
DAYS[205] = { { 100, 3000, 100 }, { 101, 2800, 100 } }
check(R.Reference(205) == 2800 and select(2, R.Reference(205)) == nil, "no usual: the Forge's last two days, 28s")
check(R.Reference(206) == nil, "nothing known: nothing to look against")
DAYS[205] = nil
-- the reference is held to the Forge's last two days when they're lower
DAYS[201] = { { 99, 3000, 200 }, { 100, 4600, 200 }, { 101, 4800, 200 } }
check(R.Reference(201) == 4600, "the lowest of usual and the last two days, not before (got " .. tostring(R.Reference(201)) .. ")")
DAYS[201] = nil

-- the share of your gold a buy may spend: 25% unless set, adjustable, off for none; a warning past half
MONEY = 500000
check(R.Share() == 25 and R.Opts(201).budget == 125000, "25% of 50g by default: 12g 50s (got " .. tostring(R.Opts(201).budget) .. ")")
check(R.ParseShare("60%") == 60 and R.ParseShare(" 40 ") == 40 and R.ParseShare("off") == false and R.ParseShare("100%") == false
  and R.ParseShare("abc") == nil and R.ParseShare("0") == nil, "typed as 60%, 40, off or 100%")
FL.DB().resellShare = 80
check(R.Opts(201).budget == 400000 and R.ShareRisky(), "80%: 40g, and risky")
FL.DB().resellShare = false
check(R.Opts(201).budget == 500000 and R.ShareRisky() and R.ShareText() == "Off", "off: all of it, risky")
FL.DB().resellMax = 200000
check(R.Opts(201).budget == 200000, "the most a buy still holds with the share off")
FL.DB().resellMax, FL.DB().resellShare = 500000, nil
check(not R.ShareRisky(50) and R.ShareRisky(51), "over half is risky, half isn't")
check(R.SpendNote(300000) == " 60% of your gold." and R.SpendNote(250000) == "", "a buy over half your gold says so")
-- on the Buy button (300 sell a day: the share, not a day's sales, is what holds it)
SOLD[201] = { 300, 18 }
FL.DB().resellShare = 100
R.Clear()
MW.AH.Deliver("commodity", 201, { { price = 2000, qty = 150 }, { price = 4500, qty = 30 } }, true)
Advance(0.5)
local big = R.Row(201)
check(big and big.n == 150 and big.cost == 300000, "a whole share: 150 for 30g (got " .. tostring(big and big.n) .. ")")
local act = FL.Action()
check(act and act.sub:find("60% of your gold.", 1, true), "Buy says 60% of your gold (got " .. tostring(act and act.sub) .. ")")
FL.S.msg = nil
FL.UI.Render() Advance(0.1)
check(visible():find("Relist at 44s 99c: +34g 11s. 60% of your gold.", 1, true), "on the panel, under Buy (got " .. visible() .. ")")
-- your most a buy leaves some of the cheap ones: the tooltip says they're cheaper than yours, and days to sell counts them
FL.DB().resellMax = 100000
R.Clear()
MW.AH.Deliver("commodity", 201, { { price = 2000, qty = 150 }, { price = 4500, qty = 30 } }, true)
Advance(0.5)
local part = R.Row(201)
local pt = part and R.TipLines(part) or {}
local function has(l, r) for _, x in ipairs(pt) do if x[1] == l and x[2] == r then return true end end return false end
check(part and part.n == 50 and has("Cheaper than yours", "100") and has("Days to sell", "0.5"), "50 of 150: 100 cheaper than yours, 0.5 days")
-- no more bought than sell in a day (the Forge's 40, watched 18 hours), and 150 cheap ones are more than that: 40
-- of them would sit behind the other 110, so it's no resell (until 11 Dec 2026: 40 bought); watched under R.HRS, not
-- held to it
SOLD[201] = { 40, 18 }
R.Clear()
MW.AH.Deliver("commodity", 201, { { price = 2000, qty = 150 }, { price = 4500, qty = 30 } }, true)
Advance(0.5)
check(R.Row(201) == nil, "40 a day, 150 cheap: no resell (got " .. tostring(R.Row(201) and R.Row(201).n) .. ")")
SOLD[201] = { 40, 5 }
R.Clear()
MW.AH.Deliver("commodity", 201, { { price = 2000, qty = 150 }, { price = 4500, qty = 30 } }, true)
Advance(0.5)
check(R.Row(201) and R.Row(201).n == 50, "watched 5 hours: the most a buy holds, 50 (got " .. tostring(R.Row(201) and R.Row(201).n) .. ")")
SOLD[201] = { 40, 18 }
FL.DB().resellMax = 500000
-- the last two days lower than the history's usual: the lower one is the usual, shown and used. Heavy Kodo Stew,
-- 8 Dec 2026: 65s, 50s, 33s, 25s a day read "Usual 54s 51c"; the owner: "obviously it is not now"
DAYS[201] = { { 100, 4800, 200 }, { 101, 4800, 200 } }
R.Clear()
MW.AH.Deliver("commodity", 201, { { price = 2000, qty = 20 }, { price = 4500, qty = 30 } }, true)
Advance(0.5)
pt = R.Row(201) and R.TipLines(R.Row(201)) or {}
check(has("Usual", "48s") and not has("Usual", "50s") and has("33s 60c and under", "20"), "usual 48s, bands of 48s")
local lines = {}
for _, x in ipairs(pt) do lines[#lines + 1] = x[1] end
check(not table.concat(lines, "|"):find("Last 2 days", 1, true), "no second price line")
DAYS[201] = nil
R.Clear()

-- the settings window: the box and the warning
SlashCmdList.MARKETWRIGHT("")
Advance(0.1)
local function shown(text) for _, fs in ipairs(FONTSTRINGS) do if fs:IsVisible() and fs.text == text then return true end end return false end
check(shown("Over half your gold a buy"), "settings warn with the share off")
FL.DB().resellShare = 25
MW.Settings.Sync()
check(not shown("Over half your gold a buy"), "and not at 25%")
local cutS
for _, fs in ipairs(FONTSTRINGS) do if fs:IsVisible() and fs.text and fs.text:find("%.%.%.$") then cutS = fs.text end end
check(not cutS, "nothing cut short in settings (cut: " .. tostring(cutS) .. ")")
FL.DB().resellShare = nil
R.Clear()

-- worth a search: one bought at the new lowest and relisted a copper under the old makes 10% after the cut
check(R.Dropped(2000, 3000) and not R.Dropped(2900, 3000), "20s under 30s is worth a look, 29s isn't")
check(R.Dropped(2590, 3000) and not R.Dropped(2591, 3000), "the edge: 25s 90c (x1.1 = 28s 49c, 29s 99c nets 28s 49c), 25s 91c not")
check(not R.Dropped(3000, 3000) and not R.Dropped(nil, 3000) and not R.Dropped(2000, nil), "no drop, or nothing to compare: no")

-- a full scan: every stackable's listings worked out, each that makes a resell searched, the most profitable first
R.Clear()
local A = C_AuctionHouse
local REPL = {
  { 205, 20, 40000, 4, "Ann" }, { 205, 30, 135000, 4, "Bob" }, { 205, 200, 1000000, 4, "Cid" },     -- no history: held to the middle
  { 206, 40, 80000, 4, "Ann" }, { 206, 30, 135000, 4, "Bob" }, { 206, 200, 1000000, 4, "Cid" },     -- more of them: more profit
  { 202, 100, 480000, 4, "Ann" },                                                                  -- all one price: nothing
  { 207, 20, 40000, 4, MW.Me() }, { 207, 200, 1000000, 4, "Cid" },                                 -- the cheap ones are yours
}
for _ = 1, 10 do REPL[#REPL + 1] = { 208, 1, 2000, 4, "Ann" } REPL[#REPL + 1] = { 208, 1, 5000, 4, "Bob" } end   -- one to a slot
USUAL[208] = { 5000, 14 }
USUAL[206], SOLD[206], USUAL[207], SOLD[207] = { 5000, 14 }, { 40, 18 }, { 5000, 14 }, { 40, 18 }
A.ReplicateItems = function() end
A.GetNumReplicateItems = function() return #REPL end
A.GetReplicateItemInfo = function(i)
  local r = REPL[i + 1]
  if not r then return nil end
  return "name", 1, r[2], 1, true, 1, 1, 0, 0, r[3], 0, false, nil, r[5], r[5], 0, r[1], true
end
A.GetReplicateItemTimeLeft = function(i) return REPL[i + 1][4] end
MarketwrightDB.lastRequest = 0
AHCALLS = {}
SlashCmdList.MARKETWRIGHT("scan")
Advance(0.5)
FireEvent("REPLICATE_ITEM_LIST_UPDATE")
for _ = 1, 40 do Advance(0.1) end
check(MW.I.Market().scanAt ~= nil, "the scan read")
local searched = {}
for _, c in ipairs(AHCALLS) do if c[1] == "search" then searched[#searched + 1] = c[2] end end
check(searched[1] == 206, "the most profitable searched first (got " .. tostring(searched[1]) .. ")")
check((R.S.hot[205] or searched[2] == 205), "the one with no history too")
check(not R.S.hot[202] and not R.S.hot[207] and not R.S.hot[208] and not R.S.tried[202] and not R.S.tried[207] and not R.S.tried[208],
  "not all one price, not your own cheap ones, not one to a slot")
check(R.S.low[202] == 4800 and R.S.low[205] == 2000 and R.S.low[207] == 5000, "each lowest noted, yours left out")
-- sent together, best first: searched in that order, whatever order they're kept in
R.S.hot, R.S.rank = {}, {}
local batch = {}
for k = 20, 1, -1 do batch[#batch + 1] = 900 + k end
R.Scanned(batch)
local order = {}
for _ = 1, 20 do local id = R.HotNext() order[#order + 1] = id R.Searching(id) end
check(order[1] == 920 and order[2] == 919 and order[20] == 901, "searched best first (got " .. tostring(order[1]) .. ", " .. tostring(order[2]) .. ")")
-- the search of one with no history: on the panel, its usual said not known
R.S.hot = {}
R.S.rank = {}
MW.AH.Deliver("commodity", 205, { { price = 2000, qty = 20 }, { price = 4500, qty = 30 }, { price = 5000, qty = 200 } }, true)
Advance(0.5)
local nc = R.Row(205)
local ntips = nc and R.TipLines(nc) or {}
local nu
for _, x in ipairs(ntips) do if x[1] == "Usual" then nu = x[2] == "not known" and x[3] == "warn" end end
check(nc and nc.n == 20 and nc.profit == 45480 and nu, "no history: held to the middle, 50s; usual not known, in yellow")
-- a search that makes no resell, of an item not on the panel: nothing added
MW.AH.Deliver("commodity", 202, { { price = 4800, qty = 100 } }, true)
Advance(0.5)
check(R.Row(202) == nil, "no resell in it: no row")
R.Clear()

-- turned off in settings: nothing waits to be searched
R.S.hot[201] = GetTime()
FL.DB().resell = false
check(R.HotNext() == nil, "off: nothing queued")
FL.DB().resell = true

-- off: what's under way stops, the panel goes
SlashCmdList.MARKETWRIGHT("resell off")
FL.UI.Render() Advance(0.1)
check(not R.On() and #R.Rows() == 0 and not FL.UI.Shown(), "off: no rows, no panel")

print(fails == 0 and "unit_resell_flow OK" or ("unit_resell_flow: " .. fails .. " failed"))
