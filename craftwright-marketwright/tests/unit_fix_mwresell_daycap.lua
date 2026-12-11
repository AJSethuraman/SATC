-- Resell's hold to a day's sales (Resell.lua R.Plan, R.Opts). The owner, 10 Dec 2026, of 1,108 Tel'Abim Bananas with
-- 138 selling a day: "would clearly not be worth scalping, based on demand and sales today".
--   * cheap ones left at the price bought from sell before yours: with them, no more than sell in a day
--   * what was bought of it in the last day comes off the day's sales
--   * a plan the day's sales held back says so ("slow"), not "none cheap enough"
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[201] = { name = "Example Herb", icon = 8, stack = 20, sell = 10 }
LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
CraftwrightDB.autoRefresh = false
FireEvent("PLAYER_LOGIN") Advance(0.1)
local MW = Marketwright
local R = MW.Resell
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local function L(price, qty) return { price = price, qty = qty } end

-- the bananas: 138 of 1,108 would sit behind the 970 left at 1s 49c for a week
local p, why = R.Plan({ L(149, 1108), L(500, 50) }, 600, { step = 1, most = 138 })
check(p == nil and why == "slow", "138 a day, 1,108 cheap: no resell, held by the day's sales (got " .. tostring(p and p.n) .. ", " .. tostring(why) .. ")")
-- the whole price cleared within a day's sales: a resell as before
p = R.Plan({ L(149, 138), L(500, 50) }, 600, { step = 1, most = 138 })
check(p and p.n == 138 and p.relist == 499 and p.ahead == 0, "138 a day, 138 cheap: all bought (got " .. tostring(p and p.n) .. ")")
-- a second price only partly reached: back to the first, relisted under the second
p = R.Plan({ L(149, 100), L(300, 100), L(500, 50) }, 600, { step = 1, most = 138 })
check(p and p.n == 100 and p.relist == 299 and p.ahead == 0, "100 then part of 100: the first 100, under 3s (got " .. tostring(p and p.n) .. ", " .. tostring(p and p.relist) .. ")")
-- your most a buy leaves some: fine while yours and those ahead sell within the day
p = R.Plan({ L(2000, 150), L(4500, 30) }, 5000, { step = 1, budget = 100000, most = 300 })
check(p and p.n == 50 and p.ahead == 100, "50 of 150 with 300 a day: stands, 100 cheaper than yours (got " .. tostring(p and p.n) .. ")")
p, why = R.Plan({ L(2000, 150), L(4500, 30) }, 5000, { step = 1, budget = 100000, most = 120 })
check(p == nil and why == "slow", "50 of 150 with 120 a day: 150 to sell first, no resell (got " .. tostring(p and p.n) .. ", " .. tostring(why) .. ")")
-- sales a day not known: your most a buy alone, as before
p = R.Plan({ L(2000, 150), L(4500, 30) }, 5000, { step = 1, budget = 100000 })
check(p and p.n == 50 and p.ahead == 100, "sales not known: 50 of 150 stands (got " .. tostring(p and p.n) .. ")")
-- under 1 a day: none bought, and the reason is the day's sales
p, why = R.Plan({ L(149, 100), L(500, 50) }, 600, { step = 1, most = 0.9 })
check(p == nil and why == "slow", "0.9 a day: none, held by the day's sales (got " .. tostring(why) .. ")")
-- nothing cheap at all is still "none"
p, why = R.Plan({ L(590, 100), L(600, 50) }, 600, { step = 1, most = 500 })
check(p == nil and why == "none", "nothing cheap: none (got " .. tostring(why) .. ")")
-- the row's tooltip says which
local function gone(w)
  for _, x in ipairs(R.TipLines({ id = 201, gone = true, why = w })) do if x[1] == "Gone" then return x[2] end end
end
check(gone("slow") == "more than sell in a day", "held by the day's sales: said so (got " .. tostring(gone("slow")) .. ")")
check(gone("none") == "none cheap enough" and gone(nil) == "none cheap enough", "none cheap: as before")

-- R.Opts: what was bought in the last day comes off the day's sales
local SOLD = { [201] = { 138, 18 }, [202] = { 138, 3 } }
MW.ForgeSold = function(id) local s = SOLD[id] if s then return s[1], s[2] end end
MW.ForgePaid = function() return nil end
local d = MW.Flips.DB()
check(d ~= nil, "saved data is there")
d.resellBought = nil
check(R.Opts(201).most == 138, "nothing bought: 138 a day (got " .. tostring(R.Opts(201).most) .. ")")
local now = MW.I.Now()
R.Bought({ id = 201 }, 100, 14900)
check(R.Opts(201).most == 38, "100 bought today: 38 more (got " .. tostring(R.Opts(201).most) .. ")")
check(R.Opts(203).most == nil, "another item, sales not known: not held")
R.Bought({ id = 201 }, 38, 5000)
check(R.Opts(201).most == 0, "138 bought today: none more (got " .. tostring(R.Opts(201).most) .. ")")
R.Bought({ id = 201 }, 5, 500)
check(R.Opts(201).most == 0, "over the day's sales: none, never under (got " .. tostring(R.Opts(201).most) .. ")")
p, why = R.Plan({ L(149, 30), L(500, 50) }, 600, R.Opts(201))
check(p == nil and why == "slow", "so no plan for it (got " .. tostring(why) .. ")")
-- a buy over a day old no longer counts
for _, b in ipairs(d.resellBought) do b.t = now - 86400 - 60 end
check(R.Opts(201).most == 138, "bought over a day ago: 138 again (got " .. tostring(R.Opts(201).most) .. ")")
-- watched too few hours: not held at all, whatever was bought
R.Bought({ id = 202 }, 500, 5000)
check(R.Opts(202).most == nil, "watched 3 hours: not held (got " .. tostring(R.Opts(202).most) .. ")")
-- a buy kept by an older copy with no count or time: read as nothing
d.resellBought[#d.resellBought + 1] = { id = 201 }
check(R.Opts(201).most == 138, "a buy with no count: nothing off")

-- /mw resell: short lines, one fact each
SAID = {}
local realSay = MW.Flips.Say
MW.Flips.Say = function(m) SAID[#SAID + 1] = m end
R.Slash("resell")
MW.Flips.Say = realSay
check(#SAID == 3, "three lines (got " .. #SAID .. ")")
check(SAID[1] and SAID[1]:find("^resell: o") and not SAID[1]:find("Stackables", 1, true), "the first: on or off and the limits (got " .. tostring(SAID[1]) .. ")")
check(SAID[2] == "Shift-click a resell to ignore it for a day.", "the second: how to ignore (got " .. tostring(SAID[2]) .. ")")
check(SAID[3] == "/mw resell on, off, ignored", "the third: the commands (got " .. tostring(SAID[3]) .. ")")
for i, s in ipairs(SAID) do
  local _, words = s:gsub("%S+", "")
  check(words <= 16, "line " .. i .. " is short (" .. words .. " words)")
end

print(fails == 0 and "unit_fix_mwresell_daycap OK" or ("unit_fix_mwresell_daycap: " .. fails .. " failed"))
