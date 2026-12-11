-- Sweeps (Marketwright/AH.lua), two fixes of 11 Dec 2026:
--   a sweep that ended because a page never came (or couldn't be asked for) is not a whole one: it still counts as
--     the last sweep, so the next isn't sent at once, but listeners are told it's short and the record for the Forge
--     writes it as a part sweep. Before, the first of a session went out as "full" with what one page had;
--   loading more of the house's list yourself (scrolling it) counts as browsing, as pressing Search does: a sweep
--     waits for it. Another add-on's already did. The sweep's own pages don't.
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

CALLS, READY = {}, true
local PAGES, shown, STUCK, BROKEN = {}, 0, false, false
C_AuctionHouse = C_AuctionHouse or {}
local A = C_AuctionHouse
A.IsThrottledMessageSystemReady = function() return READY end
A.MakeItemKey = function(id) return { itemID = id, itemLevel = 0, itemSuffix = 0 } end
A.GetItemKeyInfo = function() return { isCommodity = true } end
A.SendSearchQuery = function() end
local function key(id) return { itemID = id, itemLevel = 0, itemSuffix = 0 } end
local function page(i) local out = {} for _, r in ipairs(PAGES[i] or {}) do out[#out + 1] = { itemKey = key(r[1]), minPrice = r[2], totalQuantity = r[3] } end return out end
A.GetBrowseResults = function() local out = {} for i = 1, shown do for _, r in ipairs(page(i)) do out[#out + 1] = r end end return out end
A.HasFullBrowseResults = function() return shown >= #PAGES end
A.SendBrowseQuery = function(q)
  CALLS[#CALLS + 1] = "browse"
  shown = 1
  C_Timer.After(0.2, function() FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED") end)
end
A.RequestMoreBrowseResults = function()
  CALLS[#CALLS + 1] = "more"
  if BROKEN then error("no") end
  if STUCK then return end   -- asked for, never comes
  shown = shown + 1
  local added = page(shown)
  C_Timer.After(0.2, function() FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", added) end)
end
A.RequestMoreCommoditySearchResults = function() return false end
A.RequestMoreItemSearchResults = function() return false end
A.GetNumCommoditySearchResults = function() return 2 end
A.GetCommoditySearchResultInfo = function(_, i) return { unitPrice = 10 + i, quantity = 5, auctionID = i } end
A.HasFullCommoditySearchResults = function() return false end

MarketwrightBrain = { v = 1, collector = true }
for _, f in ipairs({ "Marketwright.lua", "Kit.lua", "AH.lua", "Inventory.lua", "Sync.lua", "Record.lua", "Recipes.lua", "Crafters.lua", "History.lua", "Settings.lua" }) do
  assert(loadfile(MW_ROOT .. "/" .. f))("Marketwright", {})
end
local MW = Marketwright
FireEvent("ADDON_LOADED", "Marketwright")
MarketwrightDB.autoScan = false
FireEvent("PLAYER_LOGIN")
Advance(0.1)
local AH = MW.AH
local done
AH.OnSwept(function(sec, n, whole) done = { sec, n, whole } end)
local function batches()
  local out = {}
  for _, b in ipairs(MarketwrightDB.outbox.b) do if b.k == "w" then out[#out + 1] = b end end
  return out
end
local function head(b) return (MW.I.Unpack(b.enc, b.data):match("^[^\n]*")) end
FireEvent("AUCTION_HOUSE_SHOW")
Advance(0.1)

-- the first sweep of the session, and page 2 never comes
PAGES = { { { 2589, 30, 900 } }, { { 4387, 1200, 40 } } }
STUCK = true
check(AH.Sweep(), "a sweep starts")
Advance(0.5)
Advance(AH.SWEEP_PAGE_WAIT + 1)
check(not AH.Sweeping(), "a page that never came: the sweep is over")
local at, _, seen, _, whole = AH.LastSweep()
check(at and seen == 1, "it counts as the last sweep, so the next waits its turn")
check(whole == false, "but not as a whole one (got " .. tostring(whole) .. ")")
check(done and done[3] == false, "listeners are told it's short (got " .. tostring(done and done[3]) .. ")")
local w = batches()
check(#w == 1 and head(w[1]):find("\tpart\t"), "the record: a part sweep, not a full one (got " .. tostring(w[1] and head(w[1])) .. ")")
local said
for _, l in ipairs(MW.LogLines()) do if l:find("sweep: page 2 never came (1 things", 1, true) then said = l end end
check(said, "and the log says which page never came")

-- the next page can't be asked for: the same
STUCK, BROKEN, done = false, true, nil
Advance(AH.SWEEP_QUIET + 1)
check(AH.Sweep(), "another")
Advance(1)
check(not AH.Sweeping() and done and done[3] == false, "a page that couldn't be asked for: short too")
check(select(5, AH.LastSweep()) == false, "the last sweep: not whole")
w = batches()
check(#w == 2 and head(w[2]):find("\tpart\t"), "the record: part again (got " .. tostring(w[2] and head(w[2])) .. ")")

-- to the end of the list: whole
BROKEN, done = false, nil
check(AH.Sweep(), "a third")
Advance(2)
check(not AH.Sweeping() and done and done[3] == true and done[2] == 2, "to the end of the list: whole")
check(select(5, AH.LastSweep()) == true, "the last sweep: whole")
w = batches()
check(#w == 3 and not head(w[3]):find("\tpart\t"), "the record: a whole sweep (got " .. tostring(w[3] and head(w[3])) .. ")")

-- scrolling the list yourself: browsing
check(AH.BrowseQuiet() == nil and AH.UserQuiet() == nil, "the sweep's own pages aren't your browsing")
A.RequestMoreBrowseResults()   -- you, at the bottom of the house's list
local q = AH.BrowseQuiet()
check(q and math.abs(q - AH.SWEEP_QUIET) < 1, "more of the list loaded by you: a sweep waits, as after a Search press (got " .. tostring(q) .. ")")
local ok, why = AH.Sweep()
check(not ok and why == "browsing", "none starts (got " .. tostring(why) .. ")")
Advance(AH.SWEEP_QUIET + 1)
check(AH.BrowseQuiet() == nil, "over in time")
-- more of an item's listings, by you: background searches wait, sweeps don't (as with opening an item)
A.RequestMoreCommoditySearchResults(2589)
check(AH.UserQuiet() and AH.BrowseQuiet() == nil, "more of an item's listings loaded by you: background searches wait")
Advance(AH.SWEEP_QUIET + 1)
check(AH.UserQuiet() == nil, "over in time")
-- Marketwright's own search asking for the rest of a busy item: not you
AH.Search(2589)
FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 2589)
check(AH.UserQuiet() == nil, "Marketwright's own ask for more of a search: not your searching")
Advance(30)

print(failures == 0 and "FIX MWAH SWEEP OK" or ("FIX MWAH SWEEP FAILS " .. failures))
