-- The Darkmoon Faire: items it takes for tickets, and the few only it sells. Its week moves their prices, so an item's
-- tooltip and page say so, and whether the Faire is on, with the Prize Ticket's icon (a flag: Flags.lua). The owner,
-- 10 Dec 2026, on Explosive Rocket's price falling from 44s to 4s 49c in three days: "we should probably mark anything
-- in MW somehow that is for the DMF ... weird price movement if not".
--
--   Marketwright.Faire.What(id)    "turn-in", "sold" or nil
--   Marketwright.Faire.Week(t)     the Faire week t falls in: start, finish (times), "Mulgore" or "Elwynn Forest";
--                                  nil when it isn't on
--   Marketwright.Faire.Next(t)     the next Faire week after t: start, finish, where
--   Marketwright.Faire.Say(id, t)  the line that says it: "Darkmoon Faire. On till Sun 13 Dec."
--
-- When: the Monday after the month's first full weekend, 4 am, for a week; Elwynn Forest in odd months, Mulgore in
-- even. As Questie works it out for Classic Era, with its note that WoW Forever "also uses this exact timeframe and
-- location rotation"; Method's WoW Forever guide (13 Nov 2026) gives the same Monday. Times are this PC's clock.
--
-- The turn-ins, from Method's guide and Warcraft Tavern's WoW Forever guide (the two agree on every item; they differ
-- on two counts, so no count is shown). Item numbers from the game's own names in this account's saved data.
-- The ones only the Faire sells: tools/vendor_supply.csv, from Questie's vendors.

local MW = Marketwright
local F = {}
MW.Faire = F

F.TURN_IN = {
  -- Yebb Neblegear: beast parts
  [5134] = true,   -- Small Furry Paw
  [11407] = true,  -- Torn Bear Pelt
  [4582] = true,   -- Soft Bushy Tail
  [5117] = true,   -- Vibrant Plume
  [11404] = true,  -- Evil Bat Eye
  [19933] = true,  -- Glowing Scorpid Blood
  -- Kerri Hicks: blacksmithing
  [3240] = true,   -- Coarse Weightstone
  [3486] = true,   -- Heavy Grinding Stone
  [3835] = true,   -- Green Iron Bracers
  [7945] = true,   -- Big Black Mace
  [12644] = true,  -- Dense Grinding Stone
  -- Rinling: engineering
  [4363] = true,   -- Copper Modulator
  [4375] = true,   -- Whirring Bronze Gizmo
  [9313] = true,   -- Green Firework
  [11590] = true,  -- Mechanical Repair Kit
  [15994] = true,  -- Thorium Widget
  -- Chronos: leatherworking
  [2309] = true,   -- Embossed Leather Boots
  [2314] = true,   -- Toughened Leather Armor
  [5739] = true,   -- Barbaric Harness
  [8185] = true,   -- Turtle Scale Leggings
  [15564] = true,  -- Rugged Armor Kit
}

F.SOLD = {
  [3358] = true,   -- Khadgar's Whisker
  [4234] = true,   -- Heavy Leather
  [4304] = true,   -- Thick Leather
  [8170] = true,   -- Rugged Leather
  [8845] = true,   -- Ghost Mushroom
  [10308] = true,  -- Scroll of Intellect IV
  [12810] = true,  -- Enchanted Leather
  [13463] = true,  -- Dreamfoil
  [13464] = true,  -- Golden Sansam
}

function F.What(id)
  id = tonumber(id)
  if F.TURN_IN[id] then return "turn-in" end
  if F.SOLD[id] then return "sold" end
end

-- the Monday it opens, by the weekday of the 1st (1 Sunday ... 7 Saturday)
local OPENS = { 9, 8, 7, 6, 5, 4, 10 }
F.OPEN_HOUR = 4

local function Opens(y, m)
  local first = date("*t", time({ year = y, month = m, day = 1, hour = 12 }))
  local s = time({ year = y, month = m, day = OPENS[first.wday], hour = F.OPEN_HOUR })
  return s, s + 7 * 86400, m % 2 == 1 and "Elwynn Forest" or "Mulgore"
end
F.Opens = Opens

local function Now() return GetServerTime and GetServerTime() or time() end

function F.Week(t)
  t = t or Now()
  local d = date("*t", t)
  -- this month's, else last month's (a week opening the 10th runs to the 17th; none crosses a month, but be sure)
  for back = 0, 1 do
    local y, m = d.year, d.month - back
    if m < 1 then y, m = y - 1, 12 end
    local s, e, where = Opens(y, m)
    if t >= s and t < e then return s, e, where end
  end
end

function F.Next(t)
  t = t or Now()
  local d = date("*t", t)
  for ahead = 0, 2 do
    local y, m = d.year, d.month + ahead
    if m > 12 then y, m = y + 1, m - 12 end
    local s, e, where = Opens(y, m)
    if s > t then return s, e, where end
  end
end

local function Day(t) return date("%a ", t) .. tonumber(date("%d", t)) .. date(" %b", t) end

-- "On till Sun 13 Dec." (the last day open: it closes at 4 am on the Monday after) or "Next Faire Mon 4 Jan."
function F.When(t)
  t = t or Now()
  local _, e = F.Week(t)
  if e then return "On till " .. Day(e - 86400) .. ".", true end
  local s = F.Next(t)
  return s and ("Next Faire " .. Day(s) .. ".") or "", false
end

function F.Say(id, t)
  local what = F.What(id)
  if not what then return nil end
  local when, on = F.When(t)
  return (what == "turn-in" and "Darkmoon Faire. " or "Darkmoon Faire sells it. ") .. when, on
end

-- its flag (MW.Flags): the Darkmoon Faire Prize Ticket's icon (item 19182), "on now" or "from Mon 4 Jan" in the
-- tooltip, as a holiday's says; "sells it, on now" for what the Faire sells. The owner, 10 Dec 2026: "we don't need
-- extra fluff like 'turn-in' right? like it should just say on now"
F.flag = MW.Flags.Add({
  key = "faire", name = "Darkmoon Faire", icon = 19182,
  Head = function() return (F.When()) end,
  Has = function(id) return F.What(id) ~= nil end,
  hot = function() return F.Week() ~= nil end,
  Tip = function(id)
    local what = F.What(id)
    local _, on = F.When()
    local s = F.Next()
    local when = on and "on now" or (s and ("from " .. Day(s))) or ""
    if what == "turn-in" then return when ~= "" and when or "turn-in" end
    return "sells it" .. (when ~= "" and (", " .. when) or "")
  end,
  Line = function(id) return F.Say(id) end,
})
