-- The Darkmoon Faire: which items it takes or sells, when it's on, and the line an item's tooltip and page show
dofile(TEST_ROOT .. "/stubs.lua")
time = time or os.time   -- the game has time(), as it has date()
ITEMS[4363] = { name = "Copper Modulator", icon = 1, stack = 20, sell = 50 }
ITEMS[13463] = { name = "Dreamfoil", icon = 1, stack = 20, sell = 50 }
ITEMS[1178] = { name = "Explosive Rocket", icon = 1, stack = 20, sell = 7 }
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
FireEvent("PLAYER_LOGIN")
Advance(0.1)
assert(loadfile(MW_ROOT .. "/Flags.lua"))("Marketwright", {})
assert(loadfile(MW_ROOT .. "/Faire.lua"))("Marketwright", {})
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local MW = Marketwright
local F = MW.Faire
local function At(y, m, d, h, mi) return time({ year = y, month = m, day = d, hour = h, min = mi or 0 }) end

-- which items
check(F.What(4363) == "turn-in", "Copper Modulator: a turn-in")
check(F.What(13463) == "sold", "Dreamfoil: the Faire sells it")
check(F.What(1178) == nil, "Explosive Rocket: nothing to do with the Faire")
check(F.What("15564") == "turn-in", "an item number as text works too")
local n = 0 for _ in pairs(F.TURN_IN) do n = n + 1 end
check(n == 21, "21 turn-ins: 6 beast parts and 5 for each of three professions (got " .. n .. ")")
for id in pairs(F.SOLD) do check(not F.TURN_IN[id], "item " .. id .. " is in one list only") end

-- when: the Monday after the month's first full weekend, 4 am, a week; odd months Elwynn, even Mulgore
-- December 2026: the 1st a Tuesday, opens Monday the 7th
local s, e, where = F.Week(At(2026, 12, 10, 12))
check(s == At(2026, 12, 7, 4) and e == At(2026, 12, 14, 4), "December 2026: Mon 7 Dec 4 am to Mon 14 Dec 4 am")
check(where == "Mulgore", "December: Mulgore (got " .. tostring(where) .. ")")
check(F.Week(At(2026, 12, 7, 3, 59)) == nil, "not yet at 3:59 am on the Monday")
check(F.Week(At(2026, 12, 7, 4)) == s, "on at 4 am")
check(F.Week(At(2026, 12, 14, 3, 59)) == s, "still on at 3:59 am the Monday after")
check(F.Week(At(2026, 12, 14, 4)) == nil, "gone at 4 am the Monday after")
-- every weekday the 1st can fall on
local cases = {
  { 2027, 1, 4, "Elwynn Forest", "a Friday" },    -- 1 Jan 2027
  { 2027, 5, 10, "Elwynn Forest", "a Saturday" }, -- 1 May 2027: the weekend is the 8th and 9th
  { 2027, 8, 9, "Mulgore", "a Sunday" },    -- 1 Aug 2027
  { 2027, 2, 8, "Mulgore", "a Monday" },          -- 1 Feb 2027
  { 2027, 6, 7, "Mulgore", "a Tuesday" },         -- 1 Jun 2027
  { 2026, 7, 6, "Elwynn Forest", "a Wednesday" },       -- 1 Jul 2026
  { 2027, 4, 5, "Mulgore", "a Thursday" },        -- 1 Apr 2027
}
for _, c in ipairs(cases) do
  local y, m, d, place, wd = c[1], c[2], c[3], c[4], c[5]
  check(date("*t", time({ year = y, month = m, day = 1, hour = 12 })).wday == ({ ["a Sunday"] = 1, ["a Monday"] = 2,
    ["a Tuesday"] = 3, ["a Wednesday"] = 4, ["a Thursday"] = 5, ["a Friday"] = 6, ["a Saturday"] = 7 })[wd],
    y .. "-" .. m .. "-01 is " .. wd)
  local ws, _, w = F.Week(At(y, m, d, 12))
  check(ws == At(y, m, d, 4) and w == place, y .. "-" .. m .. ", the 1st " .. wd .. ": opens Monday the " .. d .. " in " .. place)
  check(F.Week(At(y, m, d - 1, 12)) == nil, y .. "-" .. m .. ": not on the Sunday before")
end
-- the next one, across the year
local ns, _, nw = F.Next(At(2026, 12, 10, 12))
check(ns == At(2027, 1, 4, 4) and nw == "Elwynn Forest", "after 10 Dec 2026: Mon 4 Jan 2027, Elwynn Forest")
check(F.Next(At(2026, 12, 2, 12)) == At(2026, 12, 7, 4), "before this month's: this month's")

-- the line
local say, on = F.Say(4363, At(2026, 12, 10, 12))
check(say == "Darkmoon Faire. On till Sun 13 Dec." and on, "on now: till the Sunday (got " .. tostring(say) .. ")")
say, on = F.Say(13463, At(2026, 12, 20, 12))
check(say == "Darkmoon Faire sells it. Next Faire Mon 4 Jan." and not on, "off: the next one (got " .. tostring(say) .. ")")
check(F.Say(1178) == nil, "nothing for an item the Faire has no use for")

-- the tooltip: a row under Marketwright's, even for an item no scan has seen
SERVER = At(2026, 12, 10, 12)
local tip = {}
local fakeTip = { AddDoubleLine = function(self, l, r) tip[#tip + 1] = l .. " | " .. r end,
                  AddLine = function(self, l) tip[#tip + 1] = l end,
                  GetItem = function() return "Copper Modulator", "|cffffffff|Hitem:4363::::::::20:::::|h[Copper Modulator]|h|r" end }
GameTooltip.scripts.OnTooltipSetItem(fakeTip)
local row
for _, l in ipairs(tip) do if l:find("Darkmoon Faire") then row = l end end
check(row and row:find("| on now", 1, true) and not row:find("turn"), "tooltip: Darkmoon Faire, on now (got " .. tostring(row) .. ")")
SERVER = At(2026, 12, 20, 12)
tip = {}
fakeTip.GetItem = function() return "Dreamfoil", "|cffffffff|Hitem:13463::::::::20:::::|h[Dreamfoil]|h|r" end
GameTooltip.scripts.OnTooltipSetItem(fakeTip)
row = nil
for _, l in ipairs(tip) do if l:find("Darkmoon Faire") then row = l end end
check(row and row:find("| sells it, from Mon 4 Jan", 1, true), "tooltip off the week: sells it, and when it's next (got " .. tostring(row) .. ")")
tip = {}
fakeTip.GetItem = function() return "Explosive Rocket", "|cffffffff|Hitem:1178::::::::20:::::|h[Explosive Rocket]|h|r" end
GameTooltip.scripts.OnTooltipSetItem(fakeTip)
for _, l in ipairs(tip) do check(not l:find("Darkmoon"), "no Faire row for Explosive Rocket") end

-- the page: under the item's name
SERVER = At(2026, 12, 10, 12)
local MC = MW.Charts
MC.Show(4363, nil, "week")
local cf = _G.MarketwrightCharts
local l1 = cf.flagLines[1]
check(l1:IsShown() and l1:GetText() == "|T134400:14|t Darkmoon Faire. On till Sun 13 Dec." and not cf.line1:IsShown(), "the page says it under the name (got " .. tostring(l1:GetText()) .. ")")
local y0 = l1.points[1][3]
MC.Show(4363, { line1 = "Your 3 listed" }, "week")
check(cf.line1:GetText() == "Your 3 listed" and l1:GetText():find("Darkmoon Faire", 1, true) and l1.points[1][3] == y0 - 20,
  "a line of its own first, the Faire's under it (got " .. tostring(l1.points[1][3]) .. ")")
MC.Show(1178, nil, "week")
check(not l1:IsShown(), "no line for Explosive Rocket")

if fails > 0 then error(fails .. " check(s) failed") end
print("Darkmoon Faire: OK")
