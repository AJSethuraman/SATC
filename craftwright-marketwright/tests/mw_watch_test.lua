-- The watch list (Marketwright/Demand.lua): what's sold one at a time gets no figure worth having from full scans (8 Dec
-- 2026: Lionheart Helm read 112 sold a day, when 66 of the 73 that left came back a few gold cheaper), so the
-- expensive ones, and any you pin, are searched in turn about every 20 minutes. A search shows who sells each. The
-- owner, 8 Dec 2026: "end game stuff like BIS and pre-BIS stuff is definitely worth looking at. trinkets like from the
-- DMF", and to the list as proposed, "Yes, build it".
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

local G = 10000
local SILK, BAR, WOOL = 4306, 3575, 2592                                  -- they stack
local HELM, SAGE, ROD, BELT, DECK, TRINKET = 12640, 17743, 16206, 30001, 19267, 30002   -- sold one at a time
for id, name in pairs({ [SILK] = "Silk Cloth", [BAR] = "Iron Bar", [WOOL] = "Wool Cloth" }) do
  ITEMS[id] = { name = name, icon = 1, stack = 20, sell = 1 }
end
for id, name in pairs({ [HELM] = "Lionheart Helm", [SAGE] = "Sageblade", [ROD] = "Arcanite Rod", [BELT] = "Cheap Belt",
                        [DECK] = "Elementals Deck", [TRINKET] = "Unlisted Trinket" }) do
  ITEMS[id] = { name = name, icon = 1, stack = 1, sell = 1 }
end
for id = 31001, 31030 do ITEMS[id] = { name = "Epic " .. id, icon = 1, stack = 1, sell = 1 } end
local function single(id) return ITEMS[id] and ITEMS[id].stack == 1 end
-- nothing here is cloth: the rotation holds only what a test asks for
C_Item.GetItemInfoInstant = function(x)
  if type(x) == "string" then for id, it in pairs(ITEMS) do if it.name == x then x = id break end end end
  if type(x) ~= "number" or not ITEMS[x] then return nil end
  return x, "", "", "", 1, 7, 1
end

SEARCHED, CHAT = {}, {}
local PAGES, shown = {}, 0
C_AuctionHouse = C_AuctionHouse or {}
local A = C_AuctionHouse
A.IsThrottledMessageSystemReady = function() return true end
A.MakeItemKey = function(id) return { itemID = id, itemLevel = 0, itemSuffix = 0 } end
A.GetItemKeyInfo = function(k) return { isCommodity = not single(k.itemID) } end
local function page(i)
  local out = {}
  for _, r in ipairs(PAGES[i] or {}) do out[#out + 1] = { itemKey = A.MakeItemKey(r[1]), minPrice = r[2], totalQuantity = r[3] } end
  return out
end
A.GetBrowseResults = function() local out = {} for i = 1, shown do for _, r in ipairs(page(i)) do out[#out + 1] = r end end return out end
A.HasFullBrowseResults = function() return shown >= #PAGES end
A.SendBrowseQuery = function()
  shown = 1
  C_Timer.After(0.2, function() FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED") end)
end
A.RequestMoreBrowseResults = function()
  shown = shown + 1
  local added = page(shown)
  C_Timer.After(0.2, function() FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", added) end)
end
A.SendSearchQuery = function(k)
  SEARCHED[#SEARCHED + 1] = k.itemID
  C_Timer.After(0.2, function()
    if single(k.itemID) then FireEvent("ITEM_SEARCH_RESULTS_UPDATED", k) else FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", k.itemID) end
  end)
end
A.GetNumCommoditySearchResults = function() return 1 end
A.GetCommoditySearchResultInfo = function() return { unitPrice = 100, quantity = 5, auctionID = 101, owners = { "Abe" }, timeLeftSeconds = 7200 } end
A.HasFullCommoditySearchResults = function() return true end
A.GetNumItemSearchResults = function() return 1 end
A.GetItemSearchResultInfo = function(k) return { itemKey = k, buyoutAmount = 530 * G, quantity = 1, auctionID = 201, owners = { "Abe" }, timeLeft = 3 } end
A.HasFullItemSearchResults = function() return true end

MarketwrightBrain = { v = 1, collector = true }
for _, f in ipairs({ "Marketwright.lua", "Kit.lua", "AH.lua", "Inventory.lua", "Sync.lua", "Record.lua", "Demand.lua",
                     "Recipes.lua", "Crafters.lua", "History.lua", "Settings.lua", "Charts.lua" }) do
  assert(loadfile(MW_ROOT .. "/" .. f))("Marketwright", {})
end
local MW = Marketwright
local D, AH = MW.Demand, MW.AH
FireEvent("ADDON_LOADED", "Marketwright")
MarketwrightDB.autoScan = false
FireEvent("PLAYER_LOGIN")
Advance(0.1)
MW.ChatFrame = function() return { AddMessage = function(_, l) CHAT[#CHAT + 1] = l end } end
local function said(pat) for _, l in ipairs(CHAT) do if l:find(pat, 1, true) then return l end end end
local function slash(s) CHAT = {} SlashCmdList.MARKETWRIGHT(s) end
FireEvent("AUCTION_HOUSE_SHOW")
Advance(0.1)

-- the house's list, swept whole with nothing searched meanwhile, and everything else as at login
local function house(rows)
  MarketwrightDB.measure = false
  D.Reset()
  MarketwrightDB.watch = nil
  PAGES = { rows }
  check(AH.Sweep(), "a sweep starts")
  Advance(0.9)
  check(not AH.Sweeping(), "and ends")
  SEARCHED = {}
  MarketwrightDB.measure = nil
end
local function list(t) return table.concat(t, ",") end
local function count(id) local n = 0 for _, x in ipairs(SEARCHED) do if x == id then n = n + 1 end end return n end

check(D.GEAR_EVERY == 1200 and D.GEAR_MAX == 20 and D.GEAR_LEAST == 100 * G and D.GEAR_TURN == 5, "20 minutes, 20 items, from 100g, one search in five")

-- before the house's list has been seen: nothing to watch
check(#D.Gear() == 0, "no list seen yet: nothing watched (got " .. list(D.Gear()) .. ")")
slash("watch")
check(said("nothing on the watch list yet") and said("from 100g up"), "/mw watch says so (got " .. table.concat(CHAT, " / ") .. ")")

-- the list: sold one at a time and listed from 100g up, the most gold listed first; what stacks isn't on it
local HOUSE = { { HELM, 530 * G, 9 }, { SAGE, 768 * G, 7 }, { ROD, 115 * G, 36 }, { BELT, 50 * G, 10 }, { DECK, 100 * G, 1 },
                { SILK, 200, 100000000 }, { BAR, 150 * G, 500 } }
house(HOUSE)
check(D.Listed(HELM) == 530 * G and select(2, D.Listed(HELM)) == 9 and D.Listed(TRINKET) == 0 and select(2, D.Listed(TRINKET)) == 0,
  "what the sweep had up, and 0 for what it didn't")
check(list(D.Gear()) == list({ SAGE, HELM, ROD, DECK }), "from 100g up, by the gold listed (got " .. list(D.Gear()) .. ")")
check(D.Single(HELM) and not D.Single(SILK) and D.Single(TRINKET), "one at a time by the house's list, or because it doesn't stack")

-- searched in turn, one every D.GAP seconds while the rotation has nothing due, and not again for 20 minutes
Advance(D.GAP * 4 + 3)
check(list(SEARCHED) == list({ SAGE, HELM, ROD, DECK }), "each searched once, in order (got " .. list(SEARCHED) .. ")")
Advance(D.GEAR_EVERY - D.GAP * 4 - 30)
check(#SEARCHED == 4, "none again inside 20 minutes (got " .. list(SEARCHED) .. ")")
Advance(60 + D.GAP * 4)
check(#SEARCHED == 8 and count(SAGE) == 2 and count(DECK) == 2, "and each again after it (got " .. list(SEARCHED) .. ")")

-- its own searches don't change the list: it's the sweep's figures, not the newest search's (one listing at 530g)
check(list(D.Gear()) == list({ SAGE, HELM, ROD, DECK }), "the list after its searches (got " .. list(D.Gear()) .. ")")

-- pinned: first on the list, under 100g or not listed at all; pinned again, let go
house(HOUSE)
check(D.Pin(BELT) == true and D.Pin(TRINKET) == true, "pinned")
check(list(D.Gear()) == list({ BELT, TRINKET, SAGE, HELM, ROD, DECK }), "pinned first, the most gold listed first among them (got " .. list(D.Gear()) .. ")")
check(MarketwrightDB.watch[BELT] == true and MarketwrightDB.watch[TRINKET] == true, "kept in the saved settings")
check(D.Pin(BELT) == false and MarketwrightDB.watch[BELT] == nil, "pinned again: let go")
check(list(D.Gear()) == list({ TRINKET, SAGE, HELM, ROD, DECK }), "and off the list (got " .. list(D.Gear()) .. ")")
check(D.Pin(TRINKET, true) == true and D.Pin(TRINKET, true) == true, "told to pin: stays pinned")
check(D.Pin(TRINKET, false) == false and D.Pin(nil) == nil, "told to let go; no item, nothing")

-- pinned and it stacks: the rotation's, first, every 5 minutes; never the watch list's
house(HOUSE)
D.Want("craft", { BAR })
check(D.Pin(SILK) == true, "a stack pinned")
check(list(D.List()) == list({ SILK, BAR }), "first in the rotation (got " .. list(D.List()) .. ")")
check(list(D.Gear()) == list({ SAGE, HELM, ROD, DECK }), "not on the watch list (got " .. list(D.Gear()) .. ")")

-- one the rotation already searches every 5 minutes isn't searched on the watch list too
house(HOUSE)
D.Want("craft", { HELM })
check(list(D.Gear()) == list({ SAGE, ROD, DECK }), "in the rotation: not on the watch list (got " .. list(D.Gear()) .. ")")
D.Pin(HELM)
check(list(D.Gear()) == list({ SAGE, ROD, DECK }), "pinned as well: still the rotation's alone (got " .. list(D.Gear()) .. ")")

-- while the rotation has an item due, the watch list has one search in five
house(HOUSE)
local every = D.EVERY
D.EVERY = 1                      -- the rotation always has one due
D.Want("craft", { BAR, WOOL })
Advance(D.GAP * 10 + 3)
local got = {}
for i, id in ipairs(SEARCHED) do got[i] = single(id) and "w" or "r" end
check(table.concat(got):sub(1, 10) == "rrrrwrrrrw", "four of the rotation's, then one of the watch list's (got " .. table.concat(got) .. ")")
check(SEARCHED[5] == SAGE and SEARCHED[10] == HELM, "the watch list in its own order (got " .. list(SEARCHED) .. ")")
D.EVERY = every

-- at most D.GEAR_MAX, the most gold listed kept, a pinned one before any of them
local rows = {}
for id = 31001, 31030 do rows[#rows + 1] = { id, (id - 31000) * 100 * G, 1 } end
rows[#rows + 1] = { BELT, 50 * G, 10 }
house(rows)
D.Pin(BELT)
local g = D.Gear()
check(#g == D.GEAR_MAX and g[1] == BELT and g[2] == 31030 and g[D.GEAR_MAX] == 31012, "20 at most: the pinned one, then the 19 with the most gold listed (got " .. list(g) .. ")")

-- gone from the house's list: not watched; under 100g now: not watched
house({ { HELM, 530 * G, 9 }, { SAGE, 90 * G, 7 } })
check(list(D.Gear()) == list({ HELM }), "what's listed from 100g now (got " .. list(D.Gear()) .. ")")
-- and a new sweep changes the list at once, not a minute later
MarketwrightDB.measure = false
PAGES = { { { HELM, 530 * G, 9 }, { SAGE, 300 * G, 7 }, { ROD, 115 * G, 36 } } }
AH.Sweep()
Advance(0.9)
check(list(D.Gear()) == list({ HELM, ROD, SAGE }), "the next sweep's list (got " .. list(D.Gear()) .. ")")
-- one that stopped part way keeps the whole one's list
PAGES = { { { SAGE, 300 * G, 7 } } }
AH.Sweep()
Advance(0.9)
check(list(D.Gear()) == list({ HELM, ROD, SAGE }), "a sweep that stopped part way: the list as it was (got " .. list(D.Gear()) .. ")")
MarketwrightDB.measure = nil

-- measuring off: nothing is searched
house(HOUSE)
MarketwrightDB.measure = false
Advance(D.GAP * 3)
check(#SEARCHED == 0, "measuring off: none searched (got " .. list(SEARCHED) .. ")")
MarketwrightDB.measure = nil

-- /mw watch: the list, and pinning by name or link
house({ { HELM, 530 * G, 9 } })
MarketwrightDB.measure = false
slash("watch")
check(said("watching 1 sold one at a time") and said("Lionheart Helm: 530g, 9 listed"), "/mw watch lists them (got " .. table.concat(CHAT, " / ") .. ")")
slash("watch Unlisted Trinket")
check(said("watching Unlisted Trinket") and said("every 20 minutes") and MarketwrightDB.watch[TRINKET], "pinned by name (got " .. table.concat(CHAT, " / ") .. ")")
slash("watch")
check(said("watching 2 sold one at a time") and said("Unlisted Trinket: none listed, pinned"), "and listed as pinned (got " .. table.concat(CHAT, " / ") .. ")")
slash("watch |cffa335ee|Hitem:" .. TRINKET .. "::::::::60:::::|h[Unlisted Trinket]|h|r")
check(said("no longer pinned: Unlisted Trinket") and not MarketwrightDB.watch[TRINKET], "its link again: let go (got " .. table.concat(CHAT, " / ") .. ")")
slash("watch Silk Cloth")
check(said("watching Silk Cloth") and said("It stacks") and said("every 5 minutes"), "a stack: said to be the rotation's (got " .. table.concat(CHAT, " / ") .. ")")
slash("watch No Such Thing")
check(said('no item called "No Such Thing"'), "an item never seen (got " .. table.concat(CHAT, " / ") .. ")")
slash("help")
check(said("/mw watch <item>"), "listed with the other commands")

print(failures == 0 and "MW WATCH OK" or ("MW WATCH FAILS " .. failures))
