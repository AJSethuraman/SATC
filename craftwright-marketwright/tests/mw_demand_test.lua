-- Measuring sales at the auction house (Marketwright/Demand.lua): a few items searched in turn while the house is open
-- and you're not using it, and the collector's record notes a search that found nothing changed ("="), so the Forge
-- knows the item was watched. The owner, 6 Dec 2026: "it should able to be disabled obviously but i want to keep data
-- flowing if there is no noticeable (at all) impact".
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

-- cloth: Trade Goods (7), Cloth (5); anything else is 7, 1
ITEMS[2589] = { name = "Linen Cloth", icon = 1, stack = 20, sell = 1 }
ITEMS[14047] = { name = "Runecloth", icon = 1, stack = 20, sell = 1 }
ITEMS[3575] = { name = "Iron Bar", icon = 1, stack = 20, sell = 1 }
ITEMS[4387] = { name = "Iron Strut", icon = 1, stack = 20, sell = 1 }
ITEMS[7972] = { name = "Ichor of Undeath", icon = 1, stack = 20, sell = 1 }
local CLOTH = { [2589] = true, [14047] = true }
C_Item.GetItemInfoInstant = function(x)
  if type(x) == "string" then for id, it in pairs(ITEMS) do if it.name == x then x = id break end end end
  if type(x) ~= "number" or not ITEMS[x] then return nil end
  return x, "", "", "", 1, 7, CLOTH[x] and 5 or 1   -- itemID, type, subtype, equip slot, icon, classID, subclassID
end

COMMODITY, SEARCHED = {}, {}
C_AuctionHouse = C_AuctionHouse or {}
local A = C_AuctionHouse
A.IsThrottledMessageSystemReady = function() return true end
A.MakeItemKey = function(id) return { itemID = id, itemLevel = 0, itemSuffix = 0 } end
A.SendSearchQuery = function(key) SEARCHED[#SEARCHED + 1] = key.itemID end
A.GetItemKeyInfo = function() return { isCommodity = true } end
A.GetNumCommoditySearchResults = function(id) return #(COMMODITY[id] or {}) end
A.GetCommoditySearchResultInfo = function(id, i)
  local r = COMMODITY[id][i]
  return { unitPrice = r[1], quantity = r[2], auctionID = 100 + i, owners = r[3], timeLeftSeconds = r[4] }
end
A.HasFullCommoditySearchResults = function() return true end

MarketwrightBrain = { v = 1, collector = true }
for _, f in ipairs({ "Marketwright.lua", "Kit.lua", "AH.lua", "Inventory.lua", "Sync.lua", "Record.lua", "Demand.lua",
                     "Recipes.lua", "Crafters.lua", "History.lua", "Settings.lua" }) do
  assert(loadfile(MW_ROOT .. "/" .. f))("Marketwright", {})
end
local MW = Marketwright
local D = MW.Demand
FireEvent("ADDON_LOADED", "Marketwright")
MarketwrightDB.autoScan = false
FireEvent("PLAYER_LOGIN")
Advance(0.1)

-- the house's prices: Runecloth more listed than Linen
local m = MW.I.Market()
m.items = "2589,10,500,10\n14047,500,9000,500\n3575,400,800,400"
m.scanAt = GetServerTime()
MW.I.ResetItems()
-- you sold Ichor (by name: the mail had no id) and 2 Iron Struts lately; long ago, Iron Bars
local now = GetServerTime()
MarketwrightDB.chars = { ["Me-Realm"] = { sales = {
  a = { t = now - 3600, name = "Ichor of Undeath", n = 20 },
  b = { t = now - 7200, name = "Iron Strut", id = 4387, n = 2 },
  c = { t = now - 30 * 86400, name = "Iron Bar", id = 3575, n = 99 },
  d = { t = now - 600, name = "Iron Bar", id = 3575, n = 99, vendor = true } } } }

-- the list: Craftwright's first, then what you sold (the most first), then cloth (the most listed first)
D.Want("craftwright", { 3575, 4387 })
local L = D.List()
check(table.concat(L, ",") == "3575,4387,7972,14047,2589",
  "Craftwright's, then sold, then cloth (got " .. table.concat(L, ",") .. ")")
check(MarketwrightDB.chars["Me-Realm"].sales.a.id == 7972, "a sale's id found by its name")

-- at the house: one search, then one every D.GAP seconds, each item once
FireEvent("AUCTION_HOUSE_SHOW")
Advance(1)
check(#SEARCHED == 1 and SEARCHED[1] == 3575, "the first in the list searched (got " .. table.concat(SEARCHED, ",") .. ")")
FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 3575)
Advance(D.GAP - 2)
check(#SEARCHED == 1, "not before D.GAP")
Advance(3)
check(#SEARCHED == 2 and SEARCHED[2] == 4387, "the next after D.GAP")
-- no answer: nothing more while it's out, then on after it's given up
Advance(D.GAP + 1)
check(#SEARCHED == 3, "an answer that never came doesn't hold it up for long (got " .. #SEARCHED .. ")")
for _, id in ipairs(SEARCHED) do FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", id) end
Advance(10 * D.GAP)
check(#SEARCHED == 5, "every one searched once (got " .. #SEARCHED .. ")")
Advance(60)
check(#SEARCHED == 5, "none again before D.EVERY")
Advance(D.EVERY)
check(#SEARCHED >= 6 and SEARCHED[6] == 3575, "round again after D.EVERY, the longest waiting first")

-- you search yourself: nothing of ours for 2 minutes
Advance(D.GAP * 6)                 -- that round done
for _, id in ipairs(SEARCHED) do FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", id) end
Advance(D.EVERY - 60)              -- a minute before the next round is due
C_AuctionHouse.SendSearchQuery(A.MakeItemKey(2589), {}, true)   -- the auction house window, not us
local before = #SEARCHED
Advance(110)                       -- due for 50 seconds, but you searched 110 ago
check(#SEARCHED == before, "quiet for 2 minutes after your own search (got " .. (#SEARCHED - before) .. ")")
Advance(30)
check(#SEARCHED > before, "on again after")

-- selling: nothing
AuctionHouseFrame = { CommoditiesSellFrame = { IsVisible = function() return true end } }
before = #SEARCHED
Advance(D.EVERY + D.GAP * 6)
check(#SEARCHED == before, "nothing while you're selling")
AuctionHouseFrame = nil

-- off: nothing
SlashCmdList.MARKETWRIGHT("measure")
check(MarketwrightDB.measure == false and not D.On(), "/mw measure turns it off")
before = #SEARCHED
Advance(D.EVERY + D.GAP * 6)
check(#SEARCHED == before, "off: no searches")
SlashCmdList.MARKETWRIGHT("measure")
check(D.On(), "and on again")
FireEvent("AUCTION_HOUSE_CLOSED")
before = #SEARCHED
Advance(D.EVERY + D.GAP * 6)
check(#SEARCHED == before, "the house closed: none")

-- the record: a search with nothing changed is noted as "=", once a minute at most
local R = MW.Record
R.FlushSearches()
MarketwrightDB.outbox.b = {}
FireEvent("AUCTION_HOUSE_SHOW")
COMMODITY[2589] = { { 10, 20, { "Abe" }, 7200 } }
local function search() MW.AH.Search(2589) FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 2589) end
local function later(sec) Advance(sec) SERVER = SERVER + sec end
search()
later(30) search()
later(31) search()
later(5) search()
R.FlushSearches()
local q = {}
for _, b in ipairs(MarketwrightDB.outbox.b) do if b.k == "q" then q[#q + 1] = b end end
local text = q[1] and MW.I.Unpack(q[1].enc, q[1].data) or ""
local ls = {}
for l in (text .. "\n"):gmatch("([^\n]*)\n") do ls[#ls + 1] = l end
table.remove(ls, 1)
while ls[#ls] == "" do table.remove(ls) end
check(#ls == 2, "the listings once, then one \"=\" a minute later (got " .. #ls .. ")")
check(ls[1] and ls[1]:find(",2589,c,10:20:Abe:7200$"), "the listings (got " .. tostring(ls[1]) .. ")")
check(ls[2] and ls[2]:find(",2589,c,=$"), "nothing changed: = (got " .. tostring(ls[2]) .. ")")

print(failures == 0 and "MW DEMAND OK" or ("MW DEMAND FAILS " .. failures))
