-- A sweep: the auction house's own list of everything, a page at a time, each thing's lowest and how many are up,
-- told to whoever listens. It waits while you're browsing yourself, and stops when you start.
dofile(TEST_ROOT .. "/stubs.lua")
local failures = 0
local function check(cond, msg) if not cond then failures = failures + 1 print("FAIL: " .. msg) end end
function hooksecurefunc(t, name, f)
  local orig = t[name]
  t[name] = function(...) local r = { orig(...) } f(...) return unpack(r) end
end
C_ChatInfo = C_ChatInfo or {}
C_ChatInfo.RegisterAddonMessagePrefix = function() return true end
C_ChatInfo.SendAddonMessage = function() return 0 end
function IsInGuild() return false end

-- the house: PAGES of browse results, one page an answer
CALLS, READY = {}, true
local PAGES, shown = {}, 0
C_AuctionHouse = C_AuctionHouse or {}
local A = C_AuctionHouse
A.IsThrottledMessageSystemReady = function() return READY end
A.MakeItemKey = function(id) return { itemID = id, itemLevel = 0, itemSuffix = 0 } end
A.GetItemKeyInfo = function(key) return { isCommodity = key.itemID < 9000 } end
ITEMS[9001] = { name = "Gear Piece", icon = 1, stack = 1, sell = 100 }   -- one to an auction: its lowest is a price each
local function key(id) return { itemID = id, itemLevel = 0, itemSuffix = 0 } end
local function page(i) local out = {} for _, r in ipairs(PAGES[i] or {}) do out[#out + 1] = { itemKey = key(r[1]), minPrice = r[2], totalQuantity = r[3] } end return out end
A.GetBrowseResults = function() local out = {} for i = 1, shown do for _, r in ipairs(page(i)) do out[#out + 1] = r end end return out end
A.HasFullBrowseResults = function() return shown >= #PAGES end
A.SendBrowseQuery = function(q)
  CALLS[#CALLS + 1] = "browse " .. tostring(q and q.searchString)
  shown = 1
  C_Timer.After(0.2, function() FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED") end)
end
A.RequestMoreBrowseResults = function()
  CALLS[#CALLS + 1] = "more"
  shown = shown + 1
  local added = page(shown)
  C_Timer.After(0.2, function() FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", added) end)
end
for _, f in ipairs({ "Marketwright.lua", "Kit.lua", "AH.lua", "Inventory.lua", "Sync.lua", "Recipes.lua", "Crafters.lua", "History.lua", "Settings.lua" }) do
  assert(loadfile(MW_ROOT .. "/" .. f))("Marketwright", {})
end
local MW = Marketwright
FireEvent("ADDON_LOADED", "Marketwright")
MarketwrightDB.autoScan = false
FireEvent("PLAYER_LOGIN")
Advance(0.1)
local AH = MW.AH
local looks = {}
MW.OnLook(function(ids, kind) if kind == "browse" then for id, e in pairs(ids) do looks[id] = e end end end)
local done
AH.OnSwept(function(sec, n) done = { sec, n } end)

-- closed: no sweep
local ok, why = AH.Sweep()
check(not ok and why == "closed", "the auction house closed: none (got " .. tostring(why) .. ")")
FireEvent("AUCTION_HOUSE_SHOW")
Advance(0.1)
-- three pages: 2 things, 2, 1
PAGES = { { { 2589, 30, 900 }, { 4387, 1200, 40 } }, { { 5530, 90, 20 }, { 2840, 50, 200 } }, { { 9001, 4500, 1 } } }
ok = AH.Sweep()
check(ok and AH.Sweeping(), "started")
check(not AH.Sweep(), "one at a time")
-- the game says wait between pages: it waits
READY = false
Advance(0.3)
check(#CALLS == 1 and looks[2589] and looks[2589].b == 30 and looks[4387].q == 40, "page 1 read; waiting to ask for more")
READY = true
FireEvent("AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
Advance(0.5)
Advance(0.5)
check(CALLS[2] == "more" and CALLS[3] == "more" and #CALLS == 3, "two more pages asked for (got " .. table.concat(CALLS, ", ") .. ")")
check(looks[5530] and looks[5530].b == 90 and looks[2840].q == 200 and looks[9001] and looks[9001].b == 4500, "every page read")
check(not AH.Sweeping() and done and done[2] == 5, "done: 5 things (got " .. tostring(done and done[2]) .. ")")
local at, took, seen, pages = AH.LastSweep()
check(at and took > 0 and seen == 5 and pages == 3, "the last sweep: when, how long, 5 things, 3 pages (got " .. tostring(pages) .. ")")
local b, q = MW.Item(5530)
check(b == 90 and q == 20, "in Marketwright's prices")
-- where the sweep's time went, in the log: pages, rows a page (the first is page 1 alone), each listener by name. The
-- owner, 6 Dec 2026: "I notice some lag and slowdown when I'm doing CW and scans"
local work
for _, l in ipairs(MW.LogLines()) do if l:find("sweep work:", 1, true) then work = l end end
check(work and work:find("3 pages, rows a page 2 to 1", 1, true) and work:find("prices", 1, true) and work:find("?", 1, true),
  "the sweep's work, logged (got " .. tostring(work) .. ")")

-- you browse yourself: a sweep under way stops, and none starts for a while
CALLS, done = {}, nil
ok = AH.Sweep()
Advance(0.3)
A.SendBrowseQuery({ searchString = "linen" })   -- you, in the auction house window
check(not AH.Sweeping(), "your browse stops the sweep")
Advance(1)
check(not done, "and it isn't counted as finished")
ok, why = AH.Sweep()
check(not ok and why == "browsing", "none while you're browsing (got " .. tostring(why) .. ")")
Advance(AH.SWEEP_QUIET + 1)
check(AH.Sweep(), "a while after: again")
Advance(2)
-- a page that never comes: done with what came
PAGES = { { { 2589, 31, 900 } }, { { 4387, 1100, 40 } } }
CALLS, done = {}, nil
A.RequestMoreBrowseResults = function() CALLS[#CALLS + 1] = "more" end
AH.Sweep()
Advance(0.3)
Advance(AH.SWEEP_PAGE_WAIT + 1)
check(not AH.Sweeping() and done, "a page that never came: done with what came")
-- the house closing ends one
AH.Sweep()
FireEvent("AUCTION_HOUSE_CLOSED")
check(not AH.Sweeping(), "closing the auction house ends it")
print(failures == 0 and "SWEEP OK" or ("SWEEP FAILS " .. failures))
