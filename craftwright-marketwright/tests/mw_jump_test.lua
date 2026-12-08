-- Jumps (Marketwright/Demand.lua): a sweep sees each item's lowest price and how many are up, and can't tell units
-- bought from units their seller moved to a higher price. When one sweep shows an item's count well down or its lowest
-- price up against the sweep before, that item is searched then and there, and once more a couple of minutes on. The
-- owner, 8 Dec 2026: "like this would be automated to search that item then and there? and build it".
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

local SILK, BOLT, CORE, EGG, BAR = 4306, 2996, 10558, 6889, 3575
for id, name in pairs({ [SILK] = "Silk Cloth", [BOLT] = "Bolt of Linen Cloth", [CORE] = "Gold Power Core", [EGG] = "Small Egg",
                        [BAR] = "Iron Bar" }) do
  ITEMS[id] = { name = name, icon = 1, stack = 20, sell = 1 }
end
for id = 20001, 20012 do ITEMS[id] = { name = "Thing " .. id, icon = 1, stack = 20, sell = 1 } end
-- nothing here is cloth: the rotation holds only what a test asks for
C_Item.GetItemInfoInstant = function(x)
  if type(x) ~= "number" or not ITEMS[x] then return nil end
  return x, "", "", "", 1, 7, 1
end

-- the house: a list a page at a time, and searches that answer in a moment
SEARCHED, READY = {}, true
local PAGES, shown, AGAIN = {}, 0, false
C_AuctionHouse = C_AuctionHouse or {}
local A = C_AuctionHouse
A.IsThrottledMessageSystemReady = function() return READY end
A.MakeItemKey = function(id) return { itemID = id, itemLevel = 0, itemSuffix = 0 } end
A.GetItemKeyInfo = function() return { isCommodity = true } end
local function key(id) return { itemID = id, itemLevel = 0, itemSuffix = 0 } end
local function page(i) local out = {} for _, r in ipairs(PAGES[i] or {}) do out[#out + 1] = { itemKey = key(r[1]), minPrice = r[2], totalQuantity = r[3] } end return out end
A.GetBrowseResults = function() local out = {} for i = 1, shown do for _, r in ipairs(page(i)) do out[#out + 1] = r end end return out end
A.HasFullBrowseResults = function() return shown >= #PAGES end
A.SendBrowseQuery = function()
  shown = 1
  C_Timer.After(0.2, function() FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED") end)
end
A.RequestMoreBrowseResults = function()
  shown = shown + 1
  local added = page(shown)
  C_Timer.After(0.2, function()
    -- the game, at times: the whole list so far once more, before the page that was added
    if AGAIN then FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED") end
    FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", added)
  end)
end
A.SendSearchQuery = function(k)
  SEARCHED[#SEARCHED + 1] = k.itemID
  C_Timer.After(0.2, function() FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", k.itemID) end)
end
A.GetNumCommoditySearchResults = function() return 1 end
A.GetCommoditySearchResultInfo = function() return { unitPrice = 100, quantity = 5, auctionID = 101, owners = { "Abe" }, timeLeftSeconds = 7200 } end
A.HasFullCommoditySearchResults = function() return true end

MarketwrightBrain = { v = 1, collector = true }
for _, f in ipairs({ "Marketwright.lua", "Kit.lua", "AH.lua", "Inventory.lua", "Sync.lua", "Record.lua", "Demand.lua",
                     "Recipes.lua", "Crafters.lua", "History.lua", "Settings.lua" }) do
  assert(loadfile(MW_ROOT .. "/" .. f))("Marketwright", {})
end
local MW = Marketwright
local D, AH = MW.Demand, MW.AH
FireEvent("ADDON_LOADED", "Marketwright")
MarketwrightDB.autoScan = false
FireEvent("PLAYER_LOGIN")
Advance(0.1)
FireEvent("AUCTION_HOUSE_SHOW")
Advance(0.1)

-- one sweep of the list, a page at a time, to its end (or as far as its pages come)
local function sweep(pages)
  PAGES = pages
  check(AH.Sweep(), "a sweep starts")
  Advance(0.3 * #pages + 0.6)
  check(not AH.Sweeping(), "and ends")
end
local function ids(js) local out = {} for _, j in ipairs(js) do out[#out + 1] = j.id end return table.concat(out, ",") end
local function fresh()
  D.Reset()
  SEARCHED = {}
  Advance(D.GAP + 1)   -- the last search's gap over
end

-- what counts: units gone by enough, or the lowest price up, and worth a gold at the lowest price before
check(D.JumpWorth(200, 1000, 200, 700) == 60000, "300 of 1,000 gone at 2s: 6g worth")
check(D.JumpWorth(200, 1000, 200, 950) == nil, "50 of 1,000 gone: under a tenth")
check(D.JumpWorth(50000, 100, 50000, 97) == nil, "3 of 100 gone: too few to tell, whatever they're worth")
check(D.JumpWorth(50000, 20, 50000, 17) == nil, "3 of 20 gone, the lowest price as it was: still too few")
check(D.JumpWorth(5300000, 7, 5330000, 6) == 5300000, "one gone and the lowest price up at all: the cheapest left")
check(D.JumpWorth(5300000, 7, 5330000, 7) == nil, "none gone and the lowest price up a little: not a jump")
check(D.JumpWorth(1, 400, 1, 300) == nil, "100 gone at 1c: not worth a search")
check(D.JumpWorth(190000, 900, 250000, 900) == 190000, "none gone and the lowest price up a third: one's worth")
check(D.JumpWorth(190000, 900, 194000, 900) == nil, "the lowest price up 2%: not a jump")
check(D.JumpWorth(200, 1000, 150, 1000) == nil, "the lowest price down: an undercut, nothing left")
check(D.JumpWorth(200, 1000, nil, nil) == nil and D.JumpWorth(200, 1000, 200, 0) == nil, "gone altogether: nothing to search")
check(D.JumpWorth(nil, nil, 200, 1000) == nil, "new to the list: nothing left")
check(D.JumpWorth(200, 1000, 200, 1300) == nil, "more listed: nothing left")

-- two sweeps a minute apart: what jumped is searched, the most worth first; the rest isn't
sweep({ { { SILK, 200, 1000 }, { BOLT, 50000, 100 } }, { { CORE, 190000, 900 }, { EGG, 1, 400 } } })
check(#D.Jumps() == 0, "the first sweep: nothing to compare with")
Advance(60)
check(#SEARCHED == 0, "and nothing searched (got " .. table.concat(SEARCHED, ",") .. ")")
sweep({ { { SILK, 200, 700 }, { BOLT, 50000, 97 } }, { { CORE, 250000, 900 }, { EGG, 1, 300 } } })
-- (the second sweep's end and the first search can fall in the same moment: read what was searched)
Advance(1.5)
check(SEARCHED[1] == CORE, "the one worth most searched at once (got " .. tostring(SEARCHED[1]) .. ")")
Advance(D.GAP)
check(SEARCHED[2] == SILK and #SEARCHED == 2, "then the other, and nothing else (got " .. table.concat(SEARCHED, ",") .. ")")
-- once more each, a couple of minutes on; then no more
check(ids(D.Jumps()) == CORE .. "," .. SILK, "both wait for a second search (got " .. ids(D.Jumps()) .. ")")
Advance(D.JUMP_FOLLOW - D.GAP - 5)
check(#SEARCHED == 2, "not before it's due")
Advance(D.GAP + 6)
check(SEARCHED[3] == CORE, "the second search of the first (got " .. tostring(SEARCHED[3]) .. ")")
Advance(D.GAP + 1)
check(SEARCHED[4] == SILK, "and of the other (got " .. tostring(SEARCHED[4]) .. ")")
Advance(D.JUMP_FOLLOW * 3)
check(#SEARCHED == 4 and #D.Jumps() == 0, "twice each and done (got " .. #SEARCHED .. ")")

-- the rotation keeps its turns: a jump, one of the rotation's, a jump
fresh()
D.Want("test", { BAR })
SEARCHED = {}
sweep({ { { SILK, 200, 1000 }, { CORE, 190000, 900 } } })
Advance(60)   -- the rotation's item is searched in here; it isn't due again for D.EVERY
check(#SEARCHED == 1 and SEARCHED[1] == BAR, "the rotation's item, with no jump waiting (got " .. table.concat(SEARCHED, ",") .. ")")
D.Want("test", { BAR, EGG })   -- one more in the rotation, due now
SEARCHED = {}
sweep({ { { SILK, 200, 700 }, { CORE, 190000, 500 } } })
Advance(D.GAP * 3 + 2)
check(table.concat(SEARCHED, ",") == CORE .. "," .. EGG .. "," .. SILK,
  "a jump, the rotation's, a jump (got " .. table.concat(SEARCHED, ",") .. ")")
D.Want("test", nil)

-- a jump that can't be searched in time is dropped: by then a search tells nothing about what left
fresh()
sweep({ { { SILK, 200, 1000 } } })
Advance(60)
AuctionHouseFrame = { CommoditiesSellFrame = { IsVisible = function() return true end } }   -- you're selling: nothing of ours
sweep({ { { SILK, 200, 700 } } })
check(ids(D.Jumps()) == tostring(SILK), "the jump waits (got " .. ids(D.Jumps()) .. ")")
Advance(D.JUMP_KEEP + 1)
AuctionHouseFrame = nil
check(#D.Jumps() == 0, "too old: dropped")
Advance(D.GAP + 1)
check(#SEARCHED == 0, "and not searched (got " .. table.concat(SEARCHED, ",") .. ")")

-- a sweep that stopped part way can't say what left; the next whole one is compared with the whole one before
fresh()
local whole = { { { SILK, 200, 1000 }, { BOLT, 50000, 100 } }, { { CORE, 190000, 900 }, { EGG, 1, 400 } }, { { BAR, 300, 50 } } }
sweep(whole)
Advance(30)
PAGES = { { { SILK, 200, 700 } }, { { BOLT, 50000, 100 } } }   -- its second page never comes
A.RequestMoreBrowseResults = (function(orig) return function() A.RequestMoreBrowseResults = orig end end)(A.RequestMoreBrowseResults)
check(AH.Sweep(), "a sweep starts")
Advance(AH.SWEEP_PAGE_WAIT + 2)
check(not AH.Sweeping(), "the one that stopped part way ends")
check(#D.Jumps() == 0 and #SEARCHED == 0, "and says nothing left (got " .. ids(D.Jumps()) .. ")")
Advance(20)
sweep({ { { SILK, 200, 700 }, { BOLT, 50000, 100 } }, { { CORE, 190000, 900 }, { EGG, 1, 400 } }, { { BAR, 300, 50 } } })
check(ids(D.Jumps()):find(tostring(SILK), 1, true) or SEARCHED[1] == SILK, "the next whole one sees it against the whole one before")

-- two sweeps too far apart aren't compared: too much could have happened
fresh()
sweep({ { { SILK, 200, 1000 } } })
Advance(D.JUMP_FRESH + 30)
SEARCHED = {}
sweep({ { { SILK, 200, 700 } } })
Advance(D.GAP + 1)
check(#D.Jumps() == 0 and #SEARCHED == 0, "sweeps over D.JUMP_FRESH apart: no jump")

-- the list so far given again in the middle of a sweep isn't more of them
fresh()
AGAIN = true
local two = { { { SILK, 200, 1000 }, { BOLT, 50000, 100 } }, { { CORE, 190000, 900 }, { EGG, 1, 400 } } }
sweep(two)
AGAIN = false
Advance(60)
sweep(two)
Advance(D.GAP + 1)
check(#D.Jumps() == 0 and #SEARCHED == 0, "the same figures twice: no jump (got " .. ids(D.Jumps()) .. " " .. table.concat(SEARCHED, ",") .. ")")

-- a thing in more than one row (gear in its versions) is added up over the pages: 20 + 30 and then 30 + 20 is the
-- same 50, where the newer page alone would read 30 and then 20
fresh()
sweep({ { { 20001, 900000, 20 }, { SILK, 200, 1000 } }, { { 20001, 950000, 30 }, { BOLT, 50000, 100 } } })
Advance(60)
sweep({ { { 20001, 900000, 30 }, { SILK, 200, 1000 } }, { { 20001, 950000, 20 }, { BOLT, 50000, 100 } } })
Advance(D.GAP + 1)
check(#D.Jumps() == 0 and #SEARCHED == 0, "the same 50 in other rows: no jump (got " .. ids(D.Jumps()) .. ")")

-- many at once: the most worth wait, half of D.JUMP_MAX that stack and half sold one at a time, taking turns
fresh()
local before, after = {}, {}
for i = 1, 12 do before[i] = { 20000 + i, 1000 * i, 100 } after[i] = { 20000 + i, 1000 * i, 50 } end
MW.S.keys = MW.S.keys or {}
for i = 1, 6 do MW.S.keys[20000 + i] = { itemID = 20000 + i, itemLevel = 0, itemSuffix = 0 } end   -- 20001-20006: gear
sweep({ before })
Advance(60)
AuctionHouseFrame = { CommoditiesSellFrame = { IsVisible = function() return true end } }   -- held, so they all wait
sweep({ after })
local js = D.Jumps()
check(#js == D.JUMP_MAX, "D.JUMP_MAX wait (got " .. #js .. ")")
check(ids(js) == "20012,20006,20011,20005,20010,20004,20009,20003",
  "the most worth of each kind, what stacks and what's sold one at a time in turn (got " .. ids(js) .. ")")
AuctionHouseFrame = nil
for i = 1, 6 do MW.S.keys[20000 + i] = nil end

-- measuring off: nothing waits
fresh()
sweep({ { { SILK, 200, 1000 } } })
Advance(60)
MarketwrightDB.measure = false
sweep({ { { SILK, 200, 700 } } })
check(#D.Jumps() == 0, "off: no jumps")
MarketwrightDB.measure = nil

print(failures == 0 and "MW JUMP OK" or ("MW JUMP FAILS " .. failures))
