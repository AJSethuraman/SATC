-- Another add-on searching the auction house (Auctionator's searches, say): Marketwright's sweeps, background searches
-- and auto scan wait for it as they do for a search of yours, then go on. The owner, 10 Dec 2026: "i need MW to not
-- scan when there is any item search going on outside of itself - for at least active time rules", and of waiting
-- longer: "whole point is for them to be at the AH and sweep too. why disable it altogether???".
dofile(TEST_ROOT .. "/stubs.lua")
function hooksecurefunc(t, name, f)
  local orig = t[name]
  t[name] = function(...) local r = { orig(...) } f(...) return unpack(r) end
end
-- whose code made the call: the stack the game gives (debugstack)
local STACK
debugstack = function() return STACK or "" end
local function from(folder)
  STACK = '[string "@Interface/AddOns/' .. folder .. '/Source/Search.lua"]:41: in function <Interface/AddOns/' .. folder
    .. '/Source/Search.lua:30>\n[C]: ?\n'
end
BROWSES, SEARCHES, SCANS = {}, 0, 0
C_AuctionHouse = C_AuctionHouse or {}
C_AuctionHouse.IsThrottledMessageSystemReady = function() return true end
C_AuctionHouse.SendBrowseQuery = function(q) BROWSES[#BROWSES + 1] = q and q.searchString or "?" end
C_AuctionHouse.RequestMoreBrowseResults = function() end
C_AuctionHouse.RequestMoreCommoditySearchResults = function() return false end
C_AuctionHouse.SendSearchQuery = function() SEARCHES = SEARCHES + 1 end
C_AuctionHouse.ReplicateItems = function() SCANS = SCANS + 1 end
C_AuctionHouse.GetBrowseResults = function() return {} end
C_AuctionHouse.HasFullBrowseResults = function() return false end
ITEMS[201] = { name = "Silk Cloth", icon = 8, stack = 20, sell = 100 }
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
CraftwrightDB.autoRefresh = false
FireEvent("PLAYER_LOGIN")
local FL = Marketwright.Flips
FL.DB().on = true
Advance(0.1)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local MW, S = Marketwright, FL.S
local A = MW.AH
FL.FlipWatchList = function() return { 201 } end
CW.UI.Show() Advance(0.1)
FireEvent("AUCTION_HOUSE_SHOW") Advance(0.5)
local CX = 0
GetCursorPosition = function() return CX, 0 end
local LIST = true
AuctionHouseFrame = { BrowseResultsFrame = { IsVisible = function() return LIST end } }
local function moving(sec) for _ = 1, sec do CX = CX + 1 Advance(1) end end
local function search(id) C_AuctionHouse.SendSearchQuery({ itemID = id or 201 }, {}, false) end

-- whose search: Auctionator's is another add-on's; the game's own window is you; Marketwright's and Craftwright's ours
from("Auctionator") search()
local q, who = A.OtherQuiet()
check(q and who == "Auctionator", "Auctionator's search: noted, by name (got " .. tostring(who) .. ")")
check(A.BrowseQuiet() and A.UserQuiet(), "sweeps and background searches wait for it")
moving(200)
check(A.OtherQuiet() == nil, "over in time")
for _, f in ipairs({ "Blizzard_AuctionHouseUI", "Marketwright", "MarketwrightBrain", "Craftwright" }) do
  from(f) search()
  check(A.OtherQuiet() == nil, f .. ": not another add-on's")
end
check(A.BrowseQuiet() == nil, "opening an item yourself doesn't hold sweeps, as before")
STACK = nil
local ds = debugstack
debugstack = nil
search()
check(A.OtherQuiet() == nil, "no stack to read: taken to be you")
debugstack = ds
moving(200)

-- the waits are yours: 2 minutes from its last search with the list on screen and the mouse moving, 30 with the mouse
-- still, 15 with the list away. A run of searches holds from the last one
from("Auctionator")
for _ = 1, 5 do search() moving(20) end
q = A.OtherQuiet()
check(q and math.abs(q - 100) < 1.5, "five searches 20 s apart: 2 minutes from the last (got " .. tostring(q) .. ")")
moving(101)
check(A.OtherQuiet() == nil, "2 minutes after the last: over")
search() Advance(31)
check(A.OtherQuiet() == nil, "the mouse still 30 s: over")
LIST = false
CX = CX + 1 search() moving(10)
check(A.OtherQuiet() ~= nil, "the list away, 10 s on: waiting")
moving(6)
check(A.OtherQuiet() == nil, "the list away, 15 s on: over")
LIST = true
-- its other asks count: more of the list, a full scan
C_AuctionHouse.RequestMoreBrowseResults()
check(A.OtherQuiet() ~= nil, "more of its list: noted")
moving(200)
C_AuctionHouse.ReplicateItems()
check(A.OtherQuiet() ~= nil, "its full scan: noted")
moving(200)

-- a sweep under way stops for it, and none starts till it's over
STACK = nil
A.Sweep()
check(A.Sweeping() ~= nil, "a sweep is going")
from("Auctionator") search()
check(A.Sweeping() == nil, "Auctionator searches: the sweep stops")
local ok, why = A.Sweep()
check(not ok and why == "browsing", "and none starts (got " .. tostring(why) .. ")")
-- the watch waits too, and says why
check(FL.CheckBlocked() == "Auctionator is searching", "the watch's reason (got " .. tostring(FL.CheckBlocked()) .. ")")
-- (the stubs stand in for Marketwright's own search: AHCALLS has each)
local function searched() local k = 0 for _, c in ipairs(AHCALLS) do if c[1] == "search" then k = k + 1 end end return k end
local n = searched()
MarketwrightDB.autoScan = false   -- a full scan due would hold the watch by itself
S.watch, S.bgNext = nil, 0
for _ = 1, 20 do CX = CX + 1 Advance(0.5) end
check(searched() == n, "no watch search while it's searching (got " .. (searched() - n) .. ")")
-- the control: the same with nobody searching, a watch search goes
moving(200)
check(A.OtherQuiet() == nil, "over")
n = searched()
S.watch, S.bgNext = nil, 0
for _ = 1, 20 do CX = CX + 1 Advance(0.5) end
check(searched() > n, "nobody searching: the watch searches (got " .. (searched() - n) .. ")")
from("Auctionator") search()
STACK = nil
-- the flips line says so
S.watch = { list = { 201 }, seen = 3, lastGT = GetTime(), lastId = 201, next = GetTime() + 60, built = GetTime(),
  i = 0, fi = 0, fast = {}, isFast = {} }
local st = FL.UI.WatchStatus().text
check(st:find("^Auctionator searching: next sweep in %d+s$"), "the line names it (got '" .. st .. "')")
-- the auto scan waits; one you ask for goes
STACK = nil
MarketwrightDB.lastRequest = 0
local scans = SCANS
MW.Scan(false)
check(SCANS == scans, "auto scan: waits")
MW.Scan(true)
check(SCANS == scans + 1, "a scan you ask for: goes")
-- over: sweeping and searching again by themselves
MW.S.asked = nil
MW.S.listAt = GetTime()
moving(130)
for _ = 1, 40 do CX = CX + 1 Advance(0.5) if A.Sweeping() then break end end
check(A.OtherQuiet() == nil and A.Sweeping() ~= nil, "2 minutes on: a sweep starts by itself")

AuctionHouseFrame, GetCursorPosition, debugstack = nil, nil, nil
print(fails == 0 and "OTHER QUIET OK" or ("OTHER QUIET FAILS " .. fails))
