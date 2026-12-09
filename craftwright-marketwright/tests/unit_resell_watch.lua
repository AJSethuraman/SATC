-- Resell kept as it is now: how many sellers are behind what's bought and behind the price relisted under, a look at
-- every resell on the panel each R.RECHECK, a full scan's finds waiting long enough to be searched, and an item
-- ignored for a day. The owner, 8 Dec 2026: "the number of sellers would be helpful in the resell", "keep it updated
-- which can provide the # of sellers so it can provide if the wall is just a seller or two", and "maybe we can have an
-- "ignore for a day" thing and it will recheck a day later to see if it is relevant".
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[201] = { name = "Example Herb", icon = 8, stack = 20, sell = 10 }
ITEMS[202] = { name = "Other Herb", icon = 8, stack = 20, sell = 10 }
ITEMS[203] = { name = "Ore", icon = 8, stack = 20, sell = 10 }
function PlaySound() return true, 1 end
LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
CraftwrightDB.autoRefresh = false
FireEvent("PLAYER_LOGIN") Advance(0.1)
local MW = Marketwright
local FL, R = MW.Flips, MW.Resell
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
MW.History.Get = function() return 5000, nil, nil, 14, "forge" end
MW.ForgeSold = function() return 40, 18, 0 end
MW.ForgePaid = function() return 5000 end
MW.ForgeDays = function() return nil end
C_AuctionHouse = C_AuctionHouse or {}
C_AuctionHouse.GetItemKeyInfo = function() return { isCommodity = true } end
C_AuctionHouse.SupportsCopperValues = function() return true end
local SAID = {}
local say = FL.Say
FL.Say = function(msg) SAID[#SAID + 1] = msg say(msg) end
SlashCmdList.MARKETWRIGHT("resell on")
FireEvent("AUCTION_HOUSE_SHOW") Advance(1)
-- the clock on the wall and the game's run together here, as they do in the game
local function later(sec) SERVER = SERVER + math.floor(sec) Advance(sec) end
local function searches(id)
  local n = 0
  for _, c in ipairs(AHCALLS) do if c[1] == "search" and (not id or c[2] == id) then n = n + 1 end end
  return n
end
local function L(price, qty, owners, sellers) return { price = price, qty = qty, owners = owners, sellers = sellers } end
local function tip(row)
  local t = {}
  for _, x in ipairs(R.TipLines(row)) do t[x[1]] = { x[2], x[3] } end
  return t
end

---------------------------------------------------------------------------------------------------------------------
-- How many sellers

-- 20 at 20s from Ann and Bob, 30 at 45s from Cid alone, 200 at 50s
MW.AH.Deliver("commodity", 201, { L(2000, 12, "Ann"), L(2001, 8, "Bob/Ann"), L(4500, 30, "Cid"), L(5000, 200, "Dee/Eve/Fay") }, true)
Advance(0.5)
local row = R.Row(201)
check(row and row.plan and row.plan.sellers == 2 and row.plan.sellersAll == true, "what's bought: Ann and Bob, each once (got "
  .. tostring(row and row.plan and row.plan.sellers) .. ")")
check(row and row.plan.wall == 4500 and row.plan.wallQty == 30 and row.plan.wallSellers == 1 and row.plan.wallAll == true,
  "the price relisted under: 30 from one seller")
local t = tip(row)
check(t["From"] and t["From"][1] == "2 sellers" and t["From"][2] == nil, "the tooltip: From 2 sellers, plain (got " .. tostring(t["From"] and t["From"][1]) .. ")")
check(t["Next up at 45s"] and t["Next up at 45s"][1] == "30, 1 seller" and t["Next up at 45s"][2] == "warn",
  "Next up at 45s: 30, 1 seller, in yellow (got " .. tostring(t["Next up at 45s"] and t["Next up at 45s"][1]) .. ")")
-- no name in the row or the chat line: only counts
for _, x in ipairs(R.TipLines(row)) do
  for _, name in ipairs({ "Ann", "Bob", "Cid", "Dee" }) do
    check(not (tostring(x[1]) .. tostring(x[2])):find(name, 1, true), "no seller's name in the tooltip (" .. x[1] .. ")")
  end
end
for _, s in ipairs(SAID) do check(not s:find("Ann", 1, true) and not s:find("Cid", 1, true), "no seller's name in chat") end
-- two sellers: still yellow; three: plain
MW.AH.Deliver("commodity", 201, { L(2000, 20, "Ann"), L(4500, 30, "Cid/Dee"), L(5000, 200) }, true)
t = tip(R.Row(201))
check(t["From"][1] == "1 seller" and t["Next up at 45s"][1] == "30, 2 sellers" and t["Next up at 45s"][2] == "warn", "two sellers: in yellow")
MW.AH.Deliver("commodity", 201, { L(2000, 20, "Ann"), L(4500, 30, "Cid/Dee/Eve"), L(5000, 200) }, true)
t = tip(R.Row(201))
check(t["Next up at 45s"][1] == "30, 3 sellers" and t["Next up at 45s"][2] == nil, "three: plain")
-- no names came: said so, and not in yellow (they come a moment after the listings)
MW.AH.Deliver("commodity", 201, { L(2000, 20), L(4500, 30), L(5000, 200) }, true)
t = tip(R.Row(201))
check(t["From"][1] == "sellers not known" and t["Next up at 45s"][1] == "30, sellers not known" and t["Next up at 45s"][2] == nil,
  "no names: sellers not known, plain (got " .. tostring(t["From"][1]) .. ")")
-- some named and some not: at least that many, and one known seller of more isn't called a wall of one
MW.AH.Deliver("commodity", 201, { L(2000, 12, "Ann"), L(2001, 8), L(4500, 30, "Cid", 3), L(5000, 200) }, true)
t = tip(R.Row(201))
check(t["From"][1] == "1 or more sellers", "a price with no names: 1 or more (got " .. tostring(t["From"][1]) .. ")")
check(t["Next up at 45s"][1] == "30, 1 or more sellers" and t["Next up at 45s"][2] == nil,
  "the game says 3 sell there and named one: 1 or more, plain (got " .. tostring(t["Next up at 45s"][1]) .. ")")
-- the game's own count agrees with the names: all of them
MW.AH.Deliver("commodity", 201, { L(2000, 20, "Ann", 1), L(4500, 30, "Cid/Dee/Eve/Fay", 4), L(5000, 200) }, true)
t = tip(R.Row(201))
check(t["From"][1] == "1 seller" and t["Next up at 45s"][1] == "30, 4 sellers", "the game's count and the names agree: all of them")

-- the tooltip on the panel ends with how to ignore one
FL.UI.Render() Advance(0.1)
row = R.Row(201)
local rowBtn
for _, f in ipairs(ALLFRAMES) do if f.row == row and f:GetScript("OnClick") then rowBtn = f end end
check(rowBtn ~= nil, "the resell's row is on the panel")
rowBtn:GetScript("OnEnter")(rowBtn)
check(TIP[#TIP] == "Shift-click: ignore for a day", "the tooltip's last line says how to ignore it (got " .. tostring(TIP[#TIP]) .. ")")
local seen = false
for _, l in ipairs(TIP) do if l == "Next up at 45s  |  30, 4 sellers" then seen = true end end
check(seen, "and the sellers are in it (got " .. table.concat(TIP, " / ") .. ")")

---------------------------------------------------------------------------------------------------------------------
-- Looked at again every R.RECHECK

AHCALLS = {}
check(R.DueNext() == nil, "just searched: not due")
later(R.RECHECK - 5)
check(R.DueNext() == nil and searches() == 0, "under 2 minutes: nothing searched (got " .. searches() .. ")")
-- nothing waits for one that's due: not the sweep's next page, not the sales-measuring searches
R.S.rows[1].seen = GetTime() - R.RECHECK
check(R.DueNext() == 201, "2 minutes since its search: due")
check(R.HotNext() == nil and not FL.Waiting() and not FL.CheckDue(), "and nothing waits for it")
later(3)
check(searches(201) == 1, "searched again (got " .. searches(201) .. ")")
check(R.DueNext() == nil, "asked: not again until its answer or 2 minutes")
later(10)
check(searches(201) == 1, "once, not over and over (got " .. searches(201) .. ")")
-- the answer: the row is what's listed now
MW.AH.Deliver("commodity", 201, { L(2000, 10, "Ann"), L(4500, 30, "Cid"), L(5000, 200) }, true)
row = R.Row(201)
check(row.n == 10 and row.plan.n == 10, "the row is what's listed now: 10 (got " .. tostring(row.n) .. ")")
later(R.RECHECK - 20)
check(searches(201) == 1, "2 minutes from the answer, not from the first (got " .. searches(201) .. ")")
later(25)
check(searches(201) == 2, "and again 2 minutes on (got " .. searches(201) .. ")")
-- no answer came: tried again 2 minutes after the asking
later(R.RECHECK - 20)
check(searches(201) == 2, "no answer: not before 2 minutes (got " .. searches(201) .. ")")
later(25)
check(searches(201) == 3, "then asked again (got " .. searches(201) .. ")")
-- your own search of it counts as a look
MW.AH.Deliver("commodity", 201, { L(2000, 10, "Ann"), L(4500, 30, "Cid"), L(5000, 200) }, true)
later(R.RECHECK - 20)
check(searches(201) == 3, "a search of yours counts as its look")
-- kept on the panel while it's still one: looked at for well over the 10 minutes a row is kept after a search
for _ = 1, 8 do
  later(R.RECHECK + 5)
  MW.AH.Deliver("commodity", 201, { L(2000, 10, "Ann"), L(4500, 30, "Cid"), L(5000, 200) }, true)
end
check(#R.Rows() == 1 and R.Row(201) and R.Row(201).plan, "still on the panel after 16 minutes of looks")
-- the one waiting longest goes first; a find of the sweep's or a scan's goes before either
MW.AH.Deliver("commodity", 202, { L(2000, 20, "Ann"), L(4500, 30, "Cid"), L(5000, 200) }, true)
R.Row(201).seen, R.Row(202).seen = GetTime() - 300, GetTime() - 200
R.S.tried[201], R.S.tried[202] = nil, nil
check(R.DueNext() == 201, "the one waiting longest first")
R.Row(201).seen = GetTime() - 150
check(R.DueNext() == 202, "then the other")
R.S.hot[203] = GetTime()
AHCALLS = {}
later(1.5)
check(AHCALLS[1] and AHCALLS[1][2] == 203, "a find goes before a look at one on the panel (got " .. tostring(AHCALLS[1] and AHCALLS[1][2]) .. ")")
-- gone or bought: not looked at again, and it leaves the panel
MW.AH.Deliver("commodity", 201, { L(4500, 30, "Cid"), L(5000, 200) }, true)
MW.AH.Deliver("commodity", 202, { L(4500, 30, "Cid"), L(5000, 200) }, true)
MW.AH.Deliver("commodity", 203, { L(4500, 30, "Cid"), L(5000, 200) }, true)
check(R.Row(201).gone and R.Row(202).gone, "none cheap now: gone")
R.S.tried = {}
later(R.RECHECK + 5)
check(R.DueNext() == nil, "a gone one isn't looked at again")
R.Row(202).plan, R.Row(202).seen = { n = 1 }, GetTime() - 500
check(R.Row(202).gone and R.DueNext() == nil, "nor one a press found gone, its plan still on it")
R.Row(201).gone, R.Row(201).done, R.Row(201).plan = nil, true, { n = 1 }
R.Row(201).seen = GetTime() - 500
check(R.DueNext() == nil, "nor one bought")
later(R.KEEP)
check(#R.Rows() == 0, "and 10 minutes on they're off the panel (got " .. #R.Rows() .. ")")
-- resell off, or away from the auction house: none
MW.AH.Deliver("commodity", 201, { L(2000, 20, "Ann"), L(4500, 30, "Cid"), L(5000, 200) }, true)
R.Row(201).seen = GetTime() - 500
R.S.tried = {}
check(R.DueNext() == 201, "due")
FL.DB().resell = false
check(R.DueNext() == nil, "resell off: none")
FL.DB().resell = true
MW.S.ahOpen = false
check(R.DueNext() == nil, "away from the auction house: none")
MW.S.ahOpen = true

---------------------------------------------------------------------------------------------------------------------
-- A full scan's finds wait their turn

R.Clear()
R.S.tried = {}
R.Scanned({ 901, 902 })
R.S.hot[903] = GetTime()   -- a sweep's find
later(FL.HOT_KEEP + 5)
R.S.tried = {}             -- (the loop took one meanwhile: put back, to look at the waiting alone)
R.S.hot[901], R.S.hot[902] = R.S.hot[901] or GetTime() - 35, R.S.hot[902] or GetTime() - 35
R.S.keep[901], R.S.keep[902] = R.SCAN_KEEP, R.SCAN_KEEP
R.S.hot[903] = GetTime() - 35
local got = {}
for _ = 1, 3 do local id = R.HotNext() if id then got[id] = true R.Searching(id) end end
check(got[901] and got[902] and not got[903], "35 seconds on: the scan's finds still wait, the sweep's is dropped")
R.Clear()
R.S.tried = {}
R.S.hot[901], R.S.keep[901] = GetTime() - R.SCAN_KEEP - 1, R.SCAN_KEEP
check(R.HotNext() == nil and R.S.hot[901] == nil and R.S.keep[901] == nil, "5 minutes on: dropped")
R.Scanned({ 904 })
check(R.S.keep[904] == R.SCAN_KEEP, "a scan's find is kept 5 minutes")
R.Searching(904)
check(R.S.keep[904] == nil and R.S.hot[904] == nil, "searched: off the list")
R.Scanned({ 905 })
R.S.tried = {}
R.Clear()
check(next(R.S.hot) == nil and next(R.S.keep) == nil, "the auction house closed: none waiting, none kept")

---------------------------------------------------------------------------------------------------------------------
-- Ignored for a day

R.Clear()
R.S.tried = {}
SAID = {}
MW.AH.Deliver("commodity", 201, { L(2000, 20, "Ann"), L(4500, 30, "Cid"), L(5000, 200) }, true)
MW.AH.Deliver("commodity", 202, { L(2000, 20, "Ann"), L(4500, 30, "Cid"), L(5000, 200) }, true)
FL.UI.Render() Advance(0.1)
row = R.Row(201)
rowBtn = nil
for _, f in ipairs(ALLFRAMES) do if f.row == row and f:GetScript("OnClick") then rowBtn = f end end
-- a plain click isn't an ignore
check(R.Ignored(201) == nil, "not ignored yet")
-- Shift-click: off the panel, and it says so
SHIFT = true
AHCALLS, SAID = {}, {}
rowBtn:GetScript("OnClick")(rowBtn, "LeftButton")
SHIFT = false
check(R.Row(201) == nil and R.Row(202) ~= nil and #R.Rows() == 1, "Shift-click: that one off the panel, the other stays")
check(R.Ignored(201) == SERVER + 24 * 3600, "ignored for a day (got " .. tostring(R.Ignored(201)) .. ")")
check(FL.DB().resellOff and FL.DB().resellOff[201] == SERVER + 86400, "kept in the saved settings, so a /reload doesn't bring it back")
check(SAID[1] == "resell: Example Herb ignored for a day. /mw resell ignored", "it says so (got " .. tostring(SAID[1]) .. ")")
check(#AHCALLS == 0 and FL.S.flipReady ~= row, "nothing bought or asked, and Buy isn't on it")
-- a search of it, the sweep seeing it cheaper, a full scan finding it: none bring it back
MW.AH.Deliver("commodity", 201, { L(2000, 20, "Ann"), L(4500, 30, "Cid"), L(5000, 200) }, true)
check(R.Row(201) == nil, "a search of it: not back on the panel")
R.S.low[201] = 5000
R.Looked({ [201] = { b = 2000, q = 50 } })
check(R.S.hot[201] == nil, "the sweep sees it cheaper: not sent to be searched")
R.Scanned({ 201 })
check(R.S.hot[201] == nil, "a full scan's find: not sent either")
local ids = R.ScanRows({ [201] = { 20, 40000, 4, "Ann", 30, 135000, 4, "Bob", 200, 1000000, 4, "Cid" },
                         [202] = { 20, 40000, 4, "Ann", 30, 135000, 4, "Bob", 200, 1000000, 4, "Cid" } })
check(#ids == 1 and ids[1] == 202, "a full scan leaves it out of what it found (got " .. #ids .. ")")
-- the day runs to its last second, and no longer, whoever asks
FL.DB().resellOff[203] = SERVER + 1
check(R.Ignored(203) == SERVER + 1 and #R.IgnoredList() == 2, "a second left: still ignored")
FL.DB().resellOff[203] = SERVER
check(R.Ignored(203) == nil and #R.IgnoredList() == 1 and R.IgnoredList()[1].id == 201, "the day's up to the second: not ignored, not on the list")
FL.DB().resellOff[203] = SERVER - 5
check(R.Ignored(203) == nil and #R.IgnoredList() == 1, "nor after")
FL.DB().resellOff[203] = nil
-- /mw resell ignored
SAID = {}
SlashCmdList.MARKETWRIGHT("resell ignored")
check(SAID[1] == "resell: ignoring Example Herb (24 h left). /mw resell ignored clear brings them back.", "the list (got " .. tostring(SAID[1]) .. ")")
later(3600 * 5 + 60)
SAID = {}
SlashCmdList.MARKETWRIGHT("resell ignored")
check(SAID[1] and SAID[1]:find("Example Herb (19 h left)", 1, true), "5 hours on: 19 h left (got " .. tostring(SAID[1]) .. ")")
-- an hour short of the day: still ignored
later(3600 * 18)
check(R.Ignored(201) ~= nil, "an hour short of a day: still ignored")
R.DueNext()
check(R.S.hot[201] == nil and FL.DB().resellOff[201] ~= nil, "and not searched")
-- the day's up: searched again, to see if it's still one
AHCALLS = {}
later(3600)
check(R.Ignored(201) == nil, "a day on: not ignored")
later(3)
check(searches(201) == 1, "and searched again by itself (got " .. searches(201) .. ")")
check(FL.DB().resellOff[201] == nil, "off the saved list")
MW.AH.Deliver("commodity", 201, { L(2000, 20, "Ann"), L(4500, 30, "Cid"), L(5000, 200) }, true)
check(R.Row(201) and R.Row(201).plan, "still cheap: back on the panel")
SAID = {}
SlashCmdList.MARKETWRIGHT("resell ignored")
check(SAID[1] == "resell: none ignored. Shift-click a resell to ignore it for a day.", "none ignored now (got " .. tostring(SAID[1]) .. ")")

-- ignored while Buy was on it: Buy isn't any more
FL.S.flipReady = R.Row(201)
R.Ignore(201)
check(FL.S.flipReady == nil and R.Row(201) == nil, "ignored: Buy isn't on it")
FL.DB().resellOff[201] = nil
MW.AH.Deliver("commodity", 201, { L(2000, 20, "Ann"), L(4500, 30, "Cid"), L(5000, 200) }, true)
-- ignored with its price asked: the buy is called off
row = R.Row(201)
FL.S.flipReady = row
AHCALLS = {}
FL.Press(false) Advance(0.1)
check(FL.S.quote and FL.S.quote.flip and FL.S.quote.flip.resell, "its price is asked")
R.Ignore(201)
local cancelled = false
for _, c in ipairs(AHCALLS) do if c[1] == "cancel" then cancelled = true end end
check(cancelled and FL.S.quote == nil and FL.S.flipReady == nil and R.Row(201) == nil, "ignored: the buy called off, off the panel")
-- the other one's buy is left alone
MW.AH.Deliver("commodity", 202, { L(2000, 20, "Ann"), L(4500, 30, "Cid"), L(5000, 200) }, true)
FL.S.flipReady = R.Row(202)
FL.Press(false) Advance(0.1)
check(FL.S.quote ~= nil, "another's price asked")
R.Ignore(203)
check(FL.S.quote ~= nil and R.Row(202) ~= nil, "ignoring a different item leaves it")
FL.CancelPurchase()
-- a check of it that comes back after it's ignored doesn't put it on Buy
local late = { kind = "resell", id = 201 }
R.Live(late, "commodity", { L(2000, 20, "Ann"), L(4500, 30, "Cid"), L(5000, 200) }, true)
check(FL.S.flipReady ~= late and not late.live, "a check answered after the ignore: nothing")
-- clear: all back
SAID = {}
SlashCmdList.MARKETWRIGHT("resell ignored clear")
check(R.Ignored(201) == nil and R.Ignored(203) == nil and #R.IgnoredList() == 0, "clear: none ignored")
check(SAID[1] == "resell: none ignored. Shift-click a resell to ignore it for a day.", "and it says so (got " .. tostring(SAID[1]) .. ")")
MW.AH.Deliver("commodity", 201, { L(2000, 20, "Ann"), L(4500, 30, "Cid"), L(5000, 200) }, true)
check(R.Row(201) ~= nil, "and a search brings it back")
-- a vendor flip's row isn't ignored by a Shift-click, nor a resell already bought
local ignored = 0
local realIgnore = R.Ignore
R.Ignore = function(...) ignored = ignored + 1 return realIgnore(...) end
R.Row(201).done, R.Row(201).got = true, 20
FL.UI.Render() Advance(0.1)
rowBtn = nil
for _, f in ipairs(ALLFRAMES) do if f.row == R.Row(201) and f:GetScript("OnClick") then rowBtn = f end end
SHIFT = true
rowBtn:GetScript("OnClick")(rowBtn, "LeftButton")
SHIFT = false
check(ignored == 0 and R.Row(201) ~= nil, "one already bought isn't ignored by a Shift-click")
R.Ignore = realIgnore
-- /mw resell says how
SAID = {}
SlashCmdList.MARKETWRIGHT("resell")
check(SAID[1] and SAID[1]:find("Shift-click one to ignore it for a day. /mw resell on, off, ignored", 1, true), "/mw resell says how (got " .. tostring(SAID[1]) .. ")")

print(fails == 0 and "unit_resell_watch OK" or ("unit_resell_watch: " .. fails .. " failed"))
