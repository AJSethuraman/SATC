-- Holidays: which items a world holiday moves, when each is on, and the flag's icon (each holiday's own) and lines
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
local H, G = MW.Holidays, MW.Flags
local function At(y, m, d, h, mi) return time({ year = y, month = m, day = d, hour = h, min = mi or 0 }) end
ITEMS[17202] = { name = "Snowball", icon = 1001, stack = 20, sell = 1 }
ITEMS[22218] = { name = "Handful of Rose Petals", icon = 1002, stack = 20, sell = 1 }
ITEMS[22261] = { name = "Love Fool", icon = 1005, stack = 1, sell = 1 }
ITEMS[21540] = { name = "Elune's Lantern", icon = 1003, stack = 1, sell = 1 }
ITEMS[23247] = { name = "Burning Blossom", icon = 1004, stack = 20, sell = 1 }
ITEMS[6889] = { name = "Small Egg", icon = 1006, stack = 20, sell = 1 }
local WV, LF, LA, MS = H.LIST[1], H.LIST[2], H.LIST[3], H.LIST[4]

-- which
check(H.Of(6889) == WV and H.Of("17194") == WV, "Small Egg and Holiday Spices: Winter Veil")
check(H.Of(7912) == LF and H.Of(22261) == LA and H.Of(23247) == MS, "Solid Stone, Love Fool, Burning Blossom")
check(H.Of(1178) == nil and H.Of(1179) == nil, "Explosive Rocket, Ice Cold Milk (any innkeeper): none")
local seen = {}
for _, h in ipairs(H.LIST) do for _, id in ipairs(h.items) do check(not seen[id], "item " .. id .. " in one holiday only") seen[id] = true end end

-- when
local s, e, on = H.When(WV, At(2026, 12, 10, 12))
check(s == At(2026, 12, 15, 6) and e == At(2027, 1, 2, 6) and not on, "10 Dec: Winter Veil next, 15 Dec 6 am to 2 Jan 6 am")
check(select(3, H.When(WV, At(2026, 12, 15, 5, 59))) == false, "not yet at 5:59 am on the 15th")
check(select(3, H.When(WV, At(2026, 12, 15, 6))) == true, "on at 6 am")
s, e, on = H.When(WV, At(2027, 1, 2, 5, 59))
check(on and s == At(2026, 12, 15, 6), "still on at 5:59 am on 2 Jan, last year's")
s, e, on = H.When(WV, At(2027, 1, 2, 6))
check(not on and s == At(2027, 12, 15, 6), "gone at 6 am on 2 Jan: next December's")
s, e, on = H.When(LF, At(2026, 12, 10, 12))
check(s == At(2027, 2, 2, 10) and e == At(2027, 2, 16, 10), "Lunar Festival 2027: 2 Feb 10 am to 16 Feb 10 am")
check(H.When(LF, At(2027, 3, 1, 12)) == nil, "after it: 2028's isn't known, so nothing")
s, e = H.When(LA, At(2026, 12, 10, 12))
check(s == At(2027, 2, 11, 6) and e == At(2027, 2, 16, 6), "Love is in the Air 2027: 11 to 16 Feb, 6 am")
s, e, on = H.When(MS, At(2027, 7, 1, 12))
check(on and s == At(2027, 6, 21, 4) and e == At(2027, 7, 5, 4), "Midsummer: 21 Jun 4 am to 5 Jul 4 am")
local h, ns, ne, non = H.Next(At(2026, 12, 10, 12))
check(h == WV and ns == At(2026, 12, 15, 6) and not non, "next from 10 Dec: Winter Veil")
h, ns, ne, non = H.Next(At(2027, 1, 10, 12))
check(h == LF and ns == At(2027, 2, 2, 10), "next from 10 Jan: the Lunar Festival")
h, _, _, non = H.Next(At(2027, 2, 12, 12))
check(h == LF and non, "12 Feb, both on: the one on first in the list")
check(H.Say(WV, At(2026, 12, 10, 12)) == "From Tue 15 Dec.", "the line before: From Tue 15 Dec. (got " .. H.Say(WV, At(2026, 12, 10, 12)) .. ")")
check(H.Say(WV, At(2026, 12, 20, 12)) == "On till Fri 1 Jan.", "on: till the last full day (got " .. H.Say(WV, At(2026, 12, 20, 12)) .. ")")

-- the flag: each item its own holiday's icon and name
check(G.IconOf(22261) == 1002 and G.IconOf(6889) == 1001, "Love Fool: Love is in the Air's icon; Small Egg: Winter Veil's")
check(G.Mark(23247) == "|T1004:12|t ", "Burning Blossom: Midsummer's")
check(G.IconOf(4363) ~= 1001, "a Faire item keeps the Faire's")
SERVER = At(2026, 12, 10, 12)
local tip, tone = {}, {}
local fakeTip = { AddDoubleLine = function(self, l, r, _, _, _, rr) tip[#tip + 1] = l .. " | " .. r tone[r] = rr end,
                  AddLine = function(self, l) tip[#tip + 1] = l end }
local function Tip(id, name)
  tip = {}
  fakeTip.GetItem = function() return name, "|cffffffff|Hitem:" .. id .. "::::::::20:::::|h[" .. name .. "]|h|r" end
  GameTooltip.scripts.OnTooltipSetItem(fakeTip)
  return table.concat(tip, "\n")
end
local t = Tip(6889, "Small Egg")
check(t:find("|T1001:14|t Feast of Winter Veil | from Tue 15 Dec", 1, true) and tone["from Tue 15 Dec"] < 1, "tooltip before: its holiday, when, grey (got " .. t .. ")")
SERVER = At(2026, 12, 20, 12)
t = Tip(6889, "Small Egg")
check(t:find("Feast of Winter Veil | on now", 1, true) and tone["on now"] == 1, "tooltip during: on now, orange")
t = Tip(23247, "Burning Blossom")
check(t:find("|T1004:14|t Midsummer Fire Festival | from Mon 21 Jun", 1, true) and tone["from Mon 21 Jun"] < 1,
  "Midsummer's item in December: grey, while Winter Veil is on (got " .. t .. ")")
SERVER = At(2026, 12, 10, 12)
MW.Charts.Show(6889, nil, "week")
local l1 = _G.MarketwrightCharts.flagLines[1]
check(l1:GetText() == "|T1001:14|t Feast of Winter Veil. From Tue 15 Dec.", "the page (got " .. tostring(l1:GetText()) .. ")")
check(_G.MarketwrightCharts.title.text == "|T1001:12|t Small Egg", "the title: its icon")
check(H.flag.Head() == "Feast of Winter Veil from Tue 15 Dec.", "the list's line: the next holiday (got " .. H.flag.Head() .. ")")
SERVER = At(2026, 12, 20, 12)
check(H.flag.Head() == "Feast of Winter Veil on till Fri 1 Jan.", "and while it's on (got " .. H.flag.Head() .. ")")
SERVER = At(2027, 3, 1, 12)
check(H.flag.Head() == "Midsummer Fire Festival from Mon 21 Jun.", "in March: Midsummer (got " .. H.flag.Head() .. ")")
check(H.flag.Tip(7912) == "holiday", "Solid Stone after the festival, with next year's not known: just holiday")

-- the market window's Lists: a Holidays chip
local FORGE = { [6889] = { sold = 50, hrs = 20, usual = 300, udays = 2, typ = 320, low = 320, listed = 400, d = "20796:300:300,20797:320:400" } }
MW.ForgeItems = function() return FORGE end
MW.Brain = { at = SERVER - 3600, scans = 100, days = 2 }
SlashCmdList.MARKETWRIGHT("market")
local sp = MW.Index.Frame().panels.sectors
local chip
for _, b in ipairs(sp.flagChips.list) do if b.text.text == "Holidays" then chip = b end end
check(chip, "a Holidays chip")
chip:Click()
check(sp.head.title.text == "Holidays" and sp.goods.rows[1].cells.name.a.text:find("Small Egg", 1, true), "its list: Small Egg")

if fails > 0 then error(fails .. " check(s) failed") end
print("Holidays: OK")
