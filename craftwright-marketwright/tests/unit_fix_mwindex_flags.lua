-- Flags, fixes from the 11 Dec 2026 review:
--   the writ flag answers by number, and for an item not on the list looks its name up once, never asking the game
--   to load it (the market window asks about every item the Forge prices, about 7,000, every few seconds)
--   the writ list: no item, writ or name twice, and the lookups by item and by writ agree for every row
--   a holiday with no date known: its line has nothing dangling after the name
dofile(TEST_ROOT .. "/stubs.lua")
time = time or os.time
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
C_ChatInfo = C_ChatInfo or {}
C_ChatInfo.RegisterAddonMessagePrefix = function() return true end
C_ChatInfo.SendAddonMessage = function() return 0 end
function IsInGuild() return false end
for _, f in ipairs({ "Marketwright.lua", "Restore.lua", "Errors.lua", "Kit.lua", "AH.lua", "Inventory.lua", "Sync.lua",
                     "Record.lua", "Demand.lua", "Flips.lua", "Recipes.lua", "Crafters.lua", "History.lua", "Flags.lua",
                     "Faire.lua", "Writs.lua", "Holidays.lua", "Repair.lua", "Charts.lua", "Index.lua", "FlipsPanel.lua",
                     "Settings.lua" }) do
  assert(loadfile(MW_ROOT .. "/" .. f))("Marketwright", {})
end
local MW = Marketwright
FireEvent("ADDON_LOADED", "Marketwright")
MarketwrightDB.autoScan = false
FireEvent("PLAYER_LOGIN")
Advance(0.1)
local G, W, H = MW.Flags, MW.Writs, MW.Holidays
local function Item(id, name) ITEMS[id] = { name = name, icon = 1, stack = 20, sell = 1 } end

---------------------------------------------------------------------------------------------------------------------
-- 1. what asking costs: the game's name lookups, item-info calls and load requests, counted
local names, infos, loads = 0, 0, 0
local realName, realCInfo, realLoad, realInfo = C_Item.GetItemNameByID, C_Item.GetItemInfo, C_Item.RequestLoadItemDataByID, GetItemInfo
C_Item.GetItemNameByID = function(id) names = names + 1 return realName(id) end
C_Item.GetItemInfo = function(...) infos = infos + 1 return realCInfo(...) end
C_Item.RequestLoadItemDataByID = function(...) loads = loads + 1 return realLoad(...) end
if realInfo then GetItemInfo = function(...) infos = infos + 1 return realInfo(...) end end
local function cost(f) names, infos, loads = 0, 0, 0 f() return names, infos, loads end
local function has(id) for _, f in ipairs(G.Of(id)) do if f.key == "writ" then return true end end return false end
local function writHas(id) return W.flag.Has(id) end

Item(14047, "Runecloth")                                   -- loaded, no writ
Item(999001, "Runecloth Bag")                              -- a writ's item by its name only
Item(999002, "Craftsman's Writ: Runecloth Bag")            -- a writ by its name only
Item(4392, "Advanced Target Dummy")
-- by number: nothing asked of the game
local n, i, l = cost(function() check(writHas(4392) and writHas(264081), "an item and a writ on the list") end)
check(n == 0 and i == 0 and l == 0, "by number: no lookups (got " .. n .. ", " .. i .. ", " .. l .. ")")
-- an item the game hasn't loaded: one name lookup, no item-info call, and no request to load it
n, i, l = cost(function() check(not writHas(888001), "an unloaded item: no flag") end)
check(n <= 1 and i == 0 and l == 0, "an unloaded item: one name lookup at most, nothing loaded (got " .. n .. ", " .. i .. ", " .. l .. ")")
check(not (MW.Flips.pending and MW.Flips.pending[888001]), "and it isn't left waiting on Flips' list")
-- a loaded item with no writ: one lookup the first time, none after
n, i, l = cost(function() check(not writHas(14047), "Runecloth: no flag") end)
check(n == 1 and i == 0 and l == 0, "a loaded item: one name lookup (got " .. n .. ", " .. i .. ", " .. l .. ")")
n = cost(function() check(not writHas(14047), "Runecloth again: no flag") end)
check(n == 0, "and remembered: none the second time (got " .. n .. ")")
-- 1,000 items the game hasn't loaded, as one Compute asks: 1,000 lookups at most and nothing loaded
n, i, l = cost(function() for id = 700001, 701000 do G.Of(id) end end)
check(l == 0 and i == 0, "1,000 unloaded items: no load requests, no item-info calls (got " .. i .. ", " .. l .. ")")
-- (the other flags ask nothing by name: all of these are the writ flag's)
check(n <= 1000, "and one name lookup each at most (got " .. n .. ")")
-- by name still works, for an item and for a writ the list doesn't have by number
check(has(999001) and W.Has(999001) == true, "Runecloth Bag by its name")
check(has(999002), "a writ by its name")
local want, item = W.Wants(999002)
check(want == "Runecloth Bag" and item == W.ITEM["Runecloth Bag"], "and what it wants (got " .. tostring(want) .. ", " .. tostring(item) .. ")")
check(W.Wants(999001) == nil and W.Wants(14047) == nil and W.Has(999002) == nil, "an item isn't a writ, a writ isn't a wanted item")
n = cost(function() has(999001) has(999002) W.Wants(999002) W.Has(999001) end)
check(n == 0, "those remembered too (got " .. n .. ")")
-- a name that comes later is picked up: an unloaded item's answer isn't kept
check(not has(888002), "not loaded: no flag yet")
Item(888002, "Runecloth Bag")
check(has(888002), "its name came: the flag")
check(W.Has(nil) == nil and W.Wants(nil) == nil and W.Has("x") == nil and W.Wants("x") == nil, "no item: nothing")
C_Item.GetItemNameByID, C_Item.GetItemInfo, C_Item.RequestLoadItemDataByID, GetItemInfo = realName, realCInfo, realLoad, realInfo

---------------------------------------------------------------------------------------------------------------------
-- 2. the writ list: every row its own item, writ and name, and every lookup agreeing
local byItem, byWrit, byName, count, lo, hi = {}, {}, {}, 0, nil, nil
for k, e in ipairs(W.LIST) do
  local want, it, writ = e[1], e[2], e[3]
  check(type(want) == "string" and type(it) == "number" and type(writ) == "number", "row " .. k .. ": a name, an item, a writ")
  check(not byName[want], "a name once only: " .. tostring(want))
  check(not byItem[it], "an item once only: " .. tostring(want))
  check(not byWrit[writ], "a writ once only: " .. tostring(want))
  byName[want], byItem[it], byWrit[writ] = true, true, true
  count = count + 1
  lo, hi = math.min(lo or writ, writ), math.max(hi or writ, writ)
end
for id in pairs(byItem) do check(not byWrit[id], "no number both an item and a writ") end
check(count == 150 and lo == 264011 and hi == 264160, "150 writs, 264011 to 264160 (got " .. count .. ", " .. tostring(lo) .. ", " .. tostring(hi) .. ")")
for _, e in ipairs(W.LIST) do
  local want, it, writ = e[1], e[2], e[3]
  local a, b = W.Pair(it)
  local c, d = W.Pair(writ)
  local w2, i2 = W.Wants(writ)
  check(a == it and b == writ and c == it and d == writ, want .. ": the pair from either side")
  check(w2 == want and i2 == it, want .. ": what its writ wants")
  check(W.WritFor(it) == writ and W.Has(it) == true and W.Wants(it) == nil, want .. ": its writ, by its item")
end

---------------------------------------------------------------------------------------------------------------------
-- 3. a holiday whose next date isn't known: the name, and nothing dangling
local function At(y, m, d, h) return time({ year = y, month = m, day = d, hour = h, min = 0 }) end
SERVER = At(2028, 3, 1, 12)
check(H.When(H.Of(7912)) == nil, "Lunar Festival in 2028: not known")
check(H.flag.Line(7912) == "Lunar Festival.", "its line: the name alone (got [" .. tostring(H.flag.Line(7912)) .. "])")
check(H.flag.Line(22261) == "Love is in the Air.", "Love is in the Air's (got [" .. tostring(H.flag.Line(22261)) .. "])")
check(H.flag.Tip(7912) == "holiday", "its tooltip as before")
SERVER = At(2026, 12, 10, 12)
check(H.flag.Line(6889) == "Feast of Winter Veil. From Tue 15 Dec.", "a dated one as before (got " .. H.flag.Line(6889) .. ")")
check(H.flag.Line(7912) == "Lunar Festival. From Tue 2 Feb.", "2027's Lunar Festival as before (got " .. H.flag.Line(7912) .. ")")

if fails > 0 then error(fails .. " check(s) failed") end
print("Fix mw-index flags: OK")
