-- Sales a day weighed by how busy the hours scanned are: scans bunched in the evening don't count as a whole day of evenings
dofile(TEST_ROOT .. "/stubs.lua")
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
for _, f in ipairs({ "Marketwright.lua", "Kit.lua", "AH.lua", "Inventory.lua", "Sync.lua", "Recipes.lua", "Crafters.lua", "History.lua", "Charts.lua", "Settings.lua" }) do
  assert(loadfile(MW_ROOT .. "/" .. f))("Marketwright", {})
end
local MW = Marketwright
FireEvent("ADDON_LOADED", "Marketwright")
FireEvent("PLAYER_LOGIN")
local m = MW.I.Market()
m.days, m.spans, m.pairs = {}, {}, {}
-- the hour of the day that starts at local hour h, d days ago
local function At(d, h)
  local t = SERVER - d * 86400
  t = t - (tonumber(date("%H", t)) * 3600 + tonumber(date("%M", t)) * 60 + tonumber(date("%S", t))) + h * 3600
  return t
end
check(MW.HourWeights(14)[20] == 1, "nothing scanned yet: every hour 1")
-- three days: 4 quiet morning hours (8-12: 10 items sold an hour, 1 each) and 4 busy evening hours (18-22: 40 items)
for d = 1, 3 do
  local quiet, busy = {}, {}
  for i = 1, 40 do quiet[1000 + i] = i <= 10 and 4 or nil busy[1000 + i] = 4 end
  MW.I.AddSales(m, At(d, 8), At(d, 12), quiet, "test", "q" .. d, "me")
  MW.I.AddSales(m, At(d, 18), At(d, 22), busy, "test", "b" .. d, "me")
end
local w = MW.HourWeights(14)
local total = 0
for h = 0, 23 do total = total + w[h] end
check(math.abs(total - 24) < 1e-6, "the day adds up to 24 hours (got " .. total .. ")")
check(w[20] > w[10] * 3, "an evening hour weighs more than a morning one (got " .. w[20] .. " and " .. w[10] .. ")")
-- an item seen selling 6 in those evening hours: per day, less than 6 an hour scanned times 24
local naive = (3 * 4) / 24 * 24   -- item 1001: 4 a stretch, morning and evening, 3 days, 24 hours scanned
local per = MW.SoldPerDay(1001)
check(per and per > 0, "item 1001 has sales a day")
-- what a weighed day gives: units / (sum of hours * weight) * 24
local sold, hrs = 0, 0
for d = 1, 3 do sold = sold + 8 end
local weighed = 0
for h = 8, 11 do weighed = weighed + 3 * w[h] end
for h = 18, 21 do weighed = weighed + 3 * w[h] end
check(math.abs(per - sold / weighed * 24) < 1e-6, "sales a day = units over the weighed hours, times 24 (got " .. per .. ")")
check(per ~= sold / 24 * 24, "not just units over hours times 24")
print(fails == 0 and "MW HOURS OK" or ("MW HOURS FAILS " .. fails))
