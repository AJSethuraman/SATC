-- Holidays: the tradeable items a world holiday moves (its recipes' ingredients, what its quests ask for, what only its
-- vendors sell, the recipes it hands out). A flag (Flags.lua), each item with its own holiday's icon and dates. The
-- owner, 10 Dec 2026: "Yes, add holidays".
--
--   Marketwright.Holidays.Of(id)       the holiday an item is for, or nil
--   Marketwright.Holidays.When(h, t)   start, finish of the holiday on at t, or else the next one; nil when not known
--   Marketwright.Holidays.Next(t)      the holiday on at t, or else the next to start, with its start and finish
--
-- From ForeverDB's events (foreverdb.net/events, read from the Forever client, build 1.60.1.71346, 10 Dec 2026). It says
-- the server decides whether one runs, and none has been seen running in Forever yet. Realm time; this PC's clock here.
-- Winter Veil: 15 Dec 6 am to 2 Jan 6 am each year (ForeverDB also lists a hidden 15 Nov, 61-day schedule; not used).
-- Lunar Festival and Love is in the Air move each year: 2027's only. Midsummer: 21 Jun 4 am to 5 Jul 4 am.
-- Left out, with nothing tradeable to move: Noblegarden, Children's Week, Harvest Festival, Hallow's End (all BoP or
-- vendor goods). Items and item numbers: Wowhead's Forever tooltips, warcraft.wiki.gg and ConquestCapped's Winter Veil
-- guide (2 Dec 2026); bought only from innkeepers or always-stocked vendors left out (Ice Cold Milk, Perfume Bottle).

local MW = Marketwright
local H = {}
MW.Holidays = H

H.LIST = {
  { name = "Feast of Winter Veil", icon = 17202, yearly = { 12, 15, 6 }, days = 18, items = {
      6889,    -- Small Egg: Gingerbread Cookie and Egg Nog
      17194,   -- Holiday Spices: both, from the Smokywood Pastures vendors
      17196,   -- Holiday Spirits: Egg Nog
      17197,   -- Gingerbread Cookie: 5 for Treats for Greatfather Winter
      17198,   -- Egg Nog
      8150,    -- Deeprock Salt: The Hero of the Day
      17202,   -- Snowball: Snowmaster 9000
      17709,   -- Recipe: Elixir of Frost Power
      17725,   -- Formula: Enchant Weapon - Winter's Might
      17720,   -- Schematic: Snowmaster 9000
      17722,   -- Pattern: Gloves of the Greatfather
      17724,   -- Pattern: Green Holiday Shirt
      17706,   -- Plans: Edge of Winter
    } },
  { name = "Lunar Festival", icon = 21540, dated = { [2027] = { 2, 2, 10 } }, days = 14, items = {
      7912,    -- Solid Stone: Elune's Lantern makes an Elune Stone of one a day
      21154,   -- Festival Dress
    } },
  { name = "Love is in the Air", icon = 22218, dated = { [2027] = { 2, 11, 6 } }, days = 5, items = {
      22218,   -- Handful of Rose Petals
      22261,   -- Love Fool
    } },
  { name = "Midsummer Fire Festival", icon = 23247, yearly = { 6, 21, 4 }, days = 14, items = {
      23247,   -- Burning Blossom
    } },
}

local BY = {}
for _, h in ipairs(H.LIST) do for _, id in ipairs(h.items) do BY[id] = h end end
H.BY = BY

function H.Of(id) return BY[tonumber(id)] end

local function Now() return GetServerTime and GetServerTime() or time() end

local function Start(h, y)
  local d = h.yearly or (h.dated and h.dated[y])
  if not d then return nil end
  return time({ year = y, month = d[1], day = d[2], hour = d[3] })
end

-- the one on at t, else the next one known
function H.When(h, t)
  t = t or Now()
  local y = tonumber(date("%Y", t))
  local nextS
  for yy = y - 1, y + 1 do
    local s = Start(h, yy)
    if s then
      local e = s + h.days * 86400
      if t >= s and t < e then return s, e, true end
      if s > t and (not nextS or s < nextS) then nextS = s end
    end
  end
  if nextS then return nextS, nextS + h.days * 86400, false end
end

function H.Next(t)
  t = t or Now()
  local best, bs, be
  for _, h in ipairs(H.LIST) do
    local s, e, on = H.When(h, t)
    if on then return h, s, e, true end
    if s and (not bs or s < bs) then best, bs, be = h, s, e end
  end
  if best then return best, bs, be, false end
end

local function Day(t) return date("%a ", t) .. tonumber(date("%d", t)) .. date(" %b", t) end

-- "On till Fri 1 Jan." (the last day: it ends early on the day after) or "From Tue 15 Dec."
function H.Say(h, t)
  local s, e, on = H.When(h, t)
  if on then return "On till " .. Day(e - 86400) .. "." end
  if s then return "From " .. Day(s) .. "." end
  return ""
end

H.flag = MW.Flags.Add({
  key = "holiday", name = "Holidays", icon = 17202,
  Has = function(id) return H.Of(id) ~= nil end,
  IconFor = function(id) local h = H.Of(id) return h and h.icon end,
  NameFor = function(id) local h = H.Of(id) return h and h.name end,
  hot = function(id) local h = id and H.Of(id) return h and select(3, H.When(h)) or false end,
  Tip = function(id)
    local s, e, on = H.When(H.Of(id))
    if on then return "on now" end
    return s and ("from " .. Day(s)) or "holiday"
  end,
  -- the name alone when its next date isn't known
  Line = function(id)
    local h = H.Of(id)
    local say = H.Say(h)
    return h.name .. "." .. (say ~= "" and (" " .. say) or "")
  end,
  Head = function()
    local h, s, e, on = H.Next()
    if not h then return "" end
    return h.name .. (on and (" on till " .. Day(e - 86400) .. ".") or (" from " .. Day(s) .. "."))
  end,
})
