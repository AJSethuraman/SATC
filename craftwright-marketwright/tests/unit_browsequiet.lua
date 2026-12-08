-- You search the auction house yourself: the sweep under way stops (your search takes the house's one browse list),
-- and none starts for 2 minutes (Marketwright's AH.SWEEP_QUIET). The status line says so. On 6 Dec the owner searched
-- "Iron Strut", the line went on reading "Watching 18, 74 checked, 0s ago", and sweeps came back by themselves a while
-- later: "i searched for something and the screening stopped?"
dofile(TEST_ROOT .. "/stubs.lua")
-- the game's hook, so Marketwright sees a browse that isn't its own
function hooksecurefunc(t, name, f)
  local orig = t[name]
  t[name] = function(...) local r = { orig(...) } f(...) return unpack(r) end
end
BROWSES = {}
C_AuctionHouse = C_AuctionHouse or {}
C_AuctionHouse.IsThrottledMessageSystemReady = function() return true end
C_AuctionHouse.SendBrowseQuery = function(q) BROWSES[#BROWSES + 1] = q and q.searchString or "?" end
C_AuctionHouse.RequestMoreBrowseResults = function() end
C_AuctionHouse.SendSearchQuery = C_AuctionHouse.SendSearchQuery or function() end   -- hooked, to see you open an item
C_AuctionHouse.GetBrowseResults = function() return {} end
C_AuctionHouse.HasFullBrowseResults = function() return false end
ITEMS[201] = { name = "Silk Cloth", icon = 8, stack = 20, sell = 100 }
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
CraftwrightDB.autoRefresh = false
FireEvent("PLAYER_LOGIN")
local FL = Marketwright.Flips
FL.DB().on = true   -- vendor flips: off until turned on
Advance(0.1)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local MW, S = Marketwright, FL.S
local A = MW.AH
FL.FlipWatchList = function() return { 201 } end
CW.UI.Show() Advance(0.1)
FireEvent("AUCTION_HOUSE_SHOW") Advance(0.5)
check(MW.S.ahOpen and CW.S.ctx.ah and FL.FlipsOn(), "at the auction house, flips on")
-- a sweep of ours, under way
if not A.Sweeping() then A.Sweep() end
check(A.Sweeping() ~= nil, "a sweep is going")
check(BROWSES[#BROWSES] == "", "it's ours: the whole list (got " .. tostring(BROWSES[#BROWSES]) .. ")")
-- you type a name and press Search
C_AuctionHouse.SendBrowseQuery({ searchString = "Iron Strut", sorts = {}, filters = {}, itemClassFilters = {} })
check(A.Sweeping() == nil, "your search: the sweep stops")
local q = A.BrowseQuiet()
check(q and q > A.SWEEP_QUIET - 1, "and none for 2 minutes (got " .. tostring(q) .. ")")
-- the watch goes on (as in the screenshot), and the line says why there's no sweep
S.watch = { list = { 201 }, seen = 74, lastGT = GetTime(), lastId = 201, next = GetTime() + 60, built = GetTime(),
  i = 0, fi = 0, fast = {}, isFast = {} }
local st = FL.UI.WatchStatus().text
check(st == "You searched: next sweep in " .. A.SWEEP_QUIET .. "s",
  "the line says sweeps wait for your search (got '" .. st .. "')")
FL.UI.Render()
local left = MarketwrightFlips and MarketwrightFlips.status and MarketwrightFlips.status.left
local shown = left and left:GetText() or ""
check(shown:find("You searched", 1, true) and not shown:find("...", 1, true), "it fits the box (got '" .. shown .. "')")
-- it counts down
Advance(30)
S.watch.lastGT = GetTime()
st = FL.UI.WatchStatus().text
check(st == "You searched: next sweep in " .. (A.SWEEP_QUIET - 30) .. "s", "30 s on: counts down (got '" .. st .. "')")
-- 2 minutes on: sweeping again, and the line is back to what it was
local n = #BROWSES
for _ = 1, 200 do Advance(0.5) if A.Sweeping() then break end end
check(A.Sweeping() ~= nil and #BROWSES > n and BROWSES[#BROWSES] == "", "2 minutes on: a sweep starts by itself")
st = FL.UI.WatchStatus().text
check(not st:find("You searched", 1, true), "and the line stops saying it (got '" .. st .. "')")
-- Sooner when you're plainly not using the list a sweep would replace. The owner, 8 Dec 2026: "the sweep should
-- restart when i'm obviously doing nothing, searching paused it for a whole 2 minutes".
check(A.SWEEP_AWAY == 15 and A.SWEEP_STILL == 30 and A.SWEEP_QUIET == 120, "15 seconds away from the list, 30 with the mouse still, else 2 minutes")
local function settle() for _ = 1, 400 do Advance(0.5) if not A.Sweeping() and not A.BrowseQuiet() then break end end end
local function browse() C_AuctionHouse.SendBrowseQuery({ searchString = "Iron Strut", sorts = {}, filters = {}, itemClassFilters = {} }) end
-- the mouse moving, the list on screen: the whole 2 minutes, as before
local CX = 0
GetCursorPosition = function() return CX, 0 end
local LIST = true
AuctionHouseFrame = { BrowseResultsFrame = { IsVisible = function() return LIST end } }
browse()
for _ = 1, 100 do CX = CX + 1 Advance(1) end
check(A.BrowseQuiet() and math.abs(A.BrowseQuiet() - 20) < 1.5 and not A.Sweeping(), "reading the list, the mouse moving: 100 s on, 20 to go (got " .. tostring(A.BrowseQuiet()) .. ")")
-- the mouse still for 30 seconds: a sweep may go
browse()
CX = CX + 1 Advance(1.5)
Advance(27)
check(A.BrowseQuiet() and not A.Sweeping(), "the mouse still 28 seconds: not yet (got " .. tostring(A.BrowseQuiet()) .. ")")
Advance(3)
check(A.BrowseQuiet() == nil, "still for 30: the wait is over")
for _ = 1, 20 do Advance(0.5) if A.Sweeping() then break end end
check(A.Sweeping() ~= nil, "and a sweep starts by itself")
-- you opened an item, so the list isn't on screen: 15 seconds, the mouse moving or not, counted from opening the item
browse()
LIST = false
for _ = 1, 10 do CX = CX + 1 Advance(1) end
check(A.BrowseQuiet() and math.abs(A.BrowseQuiet() - 5) < 1.5, "the list away, 10 s on: 5 to go (got " .. tostring(A.BrowseQuiet()) .. ")")
C_AuctionHouse.SendSearchQuery({ itemID = 201 }, {}, false)     -- you open an item from it
check(A.BrowseQuiet() and A.BrowseQuiet() > A.SWEEP_AWAY - 1, "opening an item: 15 from then (got " .. tostring(A.BrowseQuiet()) .. ")")
check(A.UserQuiet() and A.UserQuiet() <= A.SWEEP_AWAY, "the background searches wait the same 15 (got " .. tostring(A.UserQuiet()) .. ")")
for _ = 1, 14 do CX = CX + 1 Advance(1) end
check(A.BrowseQuiet() ~= nil, "14 s on: still waiting")
for _ = 1, 3 do CX = CX + 1 Advance(1) end
check(A.BrowseQuiet() == nil and A.UserQuiet() == nil, "15 s on: over")
-- back on the list, the mouse moving: the 2 minutes again
browse()
LIST = true
for _ = 1, 40 do CX = CX + 1 Advance(1) end
check(A.BrowseQuiet() and math.abs(A.BrowseQuiet() - 80) < 1.5, "back on the list, the mouse moving: the 2 minutes (got " .. tostring(A.BrowseQuiet()) .. ")")
AuctionHouseFrame, GetCursorPosition = nil, nil
print(fails == 0 and "BROWSE QUIET OK" or ("BROWSE QUIET FAILS " .. fails))
