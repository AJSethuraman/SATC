-- The watch between full scans: cloth every other search ("cloth needs a more frequent check than the rest"), the
-- list carried on from where it was when it's worked out again each minute (from the top each time, a long list's end
-- was never reached), and a status line that plainly moves: "starting", then a count that goes up, and
-- "waiting for Craftwright" while its price check holds it up. Its tooltip says when sweeps wait for your own browsing.
dofile(TEST_ROOT .. "/stubs.lua")
local CLOTH = { [201] = true, [202] = true }
for id = 201, 212 do ITEMS[id] = { name = (CLOTH[id] and "Cloth " or "Thing ") .. id, icon = 1, stack = 20, sell = 100 } end
C_Item.GetItemInfoInstant = function(id)
  if CLOTH[id] then return id, "Tradeskill", "Cloth", "", 1, 7, 5 end
  return id, "Tradeskill", "Other", "", 1, 7, 11
end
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
for id = 201, 212 do FL.SellPrice(id) end
check(FL.IsCloth(201) and not FL.IsCloth(203), "cloth: class 7, subclass 5")
MW.AH.Sweep = function() return false end
MW.AH.Sweeping = function() return nil end
MW.AH.LastSweep = function() return GetTime() end
local LIST = { 203, 204, 201, 205, 206, 207, 202, 208, 209, 210, 211, 212 }
FL.FlipWatchList = function() return LIST end
CW.UI.Show() Advance(0.1)
AHCALLS = {}
FireEvent("AUCTION_HOUSE_SHOW") Advance(0.5)
FL.UI.Render()
local st = FL.UI.WatchStatus()
check(st.text == "Watching 12, starting", "before any answer: starting (got " .. st.text .. ")")
-- the search out: answered, and noted as the first
local first = AHCALLS[#AHCALLS]

-- answer every search (nothing under a vendor's price) and note the order
local order = {}
local function run(seconds)
  local stop = GetTime() + seconds
  while GetTime() < stop do
    local before = #AHCALLS
    Advance(0.2)
    for i = before + 1, #AHCALLS do
      local c = AHCALLS[i]
      if c[1] == "search" then
        order[#order + 1] = c[2]
        MW.AH.Deliver("commodity", c[2], { { price = 150, qty = 20 } }, true)
      end
    end
  end
end
if first and first[1] == "search" then
  order[1] = first[2]
  MW.AH.Deliver("commodity", first[2], { { price = 150, qty = 20 } }, true)
end
AHCALLS = {}
run(12)
check(#order >= 8, "searched along (got " .. #order .. ")")
local cloth, other = 0, 0
for i = 1, 8 do if CLOTH[order[i]] then cloth = cloth + 1 else other = other + 1 end end
local twice = false
for i = 2, #order do if order[i] == order[i - 1] then twice = true end end
check(not twice, "never the same one twice running (got " .. table.concat(order, ",") .. ")")
check(cloth == 4 and other == 4, "every other one cloth (got " .. table.concat(order, ",", 1, math.min(8, #order)) .. ")")
st = FL.UI.WatchStatus()
check(st.text:find("^Watching 12, %d+ checked, %d+s ago$"), "counting up (got " .. st.text .. ")")
local n1 = tonumber(st.text:match(", (%d+) checked"))
run(3)
local n2 = tonumber(FL.UI.WatchStatus().text:match(", (%d+) checked"))
check(n1 and n2 and n2 > n1, "the count goes up (" .. tostring(n1) .. " then " .. tostring(n2) .. ")")

-- past the minute it's worked out again: it carries on, it doesn't go back to the top
local others = {}
for _, id in ipairs(order) do if not CLOTH[id] then others[#others + 1] = id end end
local lastOther = others[#others]
order = {}
run(62)
local firstOther
for _, id in ipairs(order) do if not CLOTH[id] then firstOther = id break end end
local function pos(id) for i, x in ipairs(LIST) do if x == id then return i end end end
local seenAll = {}
for _, id in ipairs(order) do seenAll[id] = true end
local all = true
for _, id in ipairs(LIST) do if not seenAll[id] then all = false end end
check(all, "the whole list reached")
-- reach the rebuild exactly, then see what comes next
order = {}
S.watch.built = GetTime() - 61
local i0 = S.watch.i
run(3)
local nextOther
for _, id in ipairs(order) do if not CLOTH[id] then nextOther = id break end end
check(nextOther and pos(nextOther) ~= nil and pos(nextOther) > 1 or i0 == #LIST or i0 == 0, "rebuilt: carries on from where it was (got " .. tostring(nextOther) .. " after place " .. tostring(i0) .. ")")

-- Craftwright's price check holds it up (it tells Marketwright, F.Hold): it says so, and nothing's searched meanwhile
CW.S.refresh = { queue = { 1, 2, 3 }, total = 3, done = 1, money = true, cur = 1, deadline = GetTime() + 60 }
Advance(0.3)
check(FL.UI.WatchStatus().text == "Watching 12, waiting for Craftwright", "waiting for Craftwright (got " .. FL.UI.WatchStatus().text .. ")")
local held = #AHCALLS
Advance(2)
local flipSearch = false
for i = held + 1, #AHCALLS do if AHCALLS[i][1] == "search" and AHCALLS[i][2] >= 201 then flipSearch = true end end
check(not flipSearch, "no flip search while Craftwright's prices go")
CW.S.refresh = nil
Advance(6)
check(not FL.Held(true), "its hold lapses once it's done")

-- you browsed: the tooltip says how long sweeps wait
MW.AH.BrowseQuiet = function() return 85 end
st = FL.UI.WatchStatus()
check(st.quiet == 85, "the wait after your browsing is known")
MW.AH.BrowseQuiet = function() return nil end
check(FL.UI.WatchStatus().quiet == nil, "none: nothing said")

print(fails == 0 and "WATCH CLOTH OK" or ("WATCH CLOTH FAILS " .. fails))
