-- What disenchanting an item gives and what that sells for, for Alt over its tooltip. The owner, 11 Dec 2026: "i want
-- to see what happens when you disenchant and sell something in a tooltip - maybe alt".
--
-- The table, looked up 11 Dec 2026 (no Forever-only odds are published anywhere):
-- * Item level bands: the Forever client's ItemDisenchantLoot (wago.tools, builds 1.60.1.70425 and 1.60.1.71346). Same
--   as Classic Era 1.15.9 except blues can be disenchanted from item level 5 (Era: 20).
-- * Results and chances: Classic 1.12, warcraft.wiki.gg "Disenchanting tables". Where sources disagreed (weapons 21-30,
--   Dream Dust 51-55, weapons 51-60) the two that agreed are used.
-- * Blue items 5-15: no source gives a result, so nothing is guessed ("not known").
-- * The game doesn't say which items have the no-disenchant flag; tabards and shirts are left out by slot. So an
--   estimate, and said so.
local _, ns = ...
local MW = Marketwright
local D = {}
MW.Disenchant = D

local SD, SOUL, VIS, DREAM, ILL = 10940, 11083, 11137, 11176, 16204
local LMAG, GMAG, LAST, GAST, LMYS, GMYS = 10938, 10939, 10998, 11082, 11134, 11135
local LNET, GNET, LETE, GETE = 11174, 11175, 16202, 16203
local SGLI, LGLI, SGLO, LGLO, SRAD, LRAD, SBRI, LBRI, NEXUS = 10978, 11084, 11138, 11139, 11177, 11178, 14343, 14344, 20725

-- { from, to, armor, weapon }; a result is { item, least, most, percent }
local GREEN = {
  { 5, 15, { { SD, 1, 2, 80 }, { LMAG, 1, 2, 20 } }, { { LMAG, 1, 2, 80 }, { SD, 1, 2, 20 } } },
  { 16, 20, { { SD, 2, 3, 75 }, { GMAG, 1, 2, 20 }, { SGLI, 1, 1, 5 } }, { { GMAG, 1, 2, 75 }, { SD, 2, 3, 20 }, { SGLI, 1, 1, 5 } } },
  { 21, 25, { { SD, 4, 6, 75 }, { LAST, 1, 2, 15 }, { SGLI, 1, 1, 10 } }, { { LAST, 1, 2, 75 }, { SD, 4, 6, 15 }, { SGLI, 1, 1, 10 } } },
  { 26, 30, { { SOUL, 1, 2, 75 }, { GAST, 1, 2, 20 }, { LGLI, 1, 1, 5 } }, { { GAST, 1, 2, 75 }, { SOUL, 1, 2, 20 }, { LGLI, 1, 1, 5 } } },
  { 31, 35, { { SOUL, 2, 5, 75 }, { LMYS, 1, 2, 20 }, { SGLO, 1, 1, 5 } }, { { LMYS, 1, 2, 75 }, { SOUL, 2, 5, 20 }, { SGLO, 1, 1, 5 } } },
  { 36, 40, { { VIS, 1, 2, 75 }, { GMYS, 1, 2, 20 }, { LGLO, 1, 1, 5 } }, { { GMYS, 1, 2, 75 }, { VIS, 1, 2, 20 }, { LGLO, 1, 1, 5 } } },
  { 41, 45, { { VIS, 2, 5, 75 }, { LNET, 1, 2, 20 }, { SRAD, 1, 1, 5 } }, { { LNET, 1, 2, 75 }, { VIS, 2, 5, 20 }, { SRAD, 1, 1, 5 } } },
  { 46, 50, { { DREAM, 1, 2, 75 }, { GNET, 1, 2, 20 }, { LRAD, 1, 1, 5 } }, { { GNET, 1, 2, 75 }, { DREAM, 1, 2, 20 }, { LRAD, 1, 1, 5 } } },
  { 51, 55, { { DREAM, 2, 5, 75 }, { LETE, 1, 2, 20 }, { SBRI, 1, 1, 5 } }, { { LETE, 1, 2, 75 }, { DREAM, 2, 5, 22 }, { SBRI, 1, 1, 3 } } },
  { 56, 60, { { ILL, 1, 2, 75 }, { GETE, 1, 2, 20 }, { LBRI, 1, 1, 5 } }, { { GETE, 1, 2, 75 }, { ILL, 1, 2, 22 }, { LBRI, 1, 1, 3 } } },
  { 61, 99, { { ILL, 2, 5, 75 }, { GETE, 2, 3, 20 }, { LBRI, 1, 1, 5 } }, { { GETE, 2, 3, 75 }, { ILL, 2, 5, 22 }, { LBRI, 1, 1, 3 } } },
}
-- blue and purple: the same for armor and weapons. A band with no results is one no source gives.
local BLUE = {
  { 5, 15, nil },
  { 16, 25, { { SGLI, 1, 1, 100 } } },
  { 26, 30, { { LGLI, 1, 1, 100 } } },
  { 31, 35, { { SGLO, 1, 1, 100 } } },
  { 36, 40, { { LGLO, 1, 1, 100 } } },
  { 41, 45, { { SRAD, 1, 1, 100 } } },
  { 46, 50, { { LRAD, 1, 1, 100 } } },
  { 51, 55, { { SBRI, 1, 1, 100 } } },
  { 56, 60, { { LBRI, 1, 1, 100 } } },
  { 61, 99, { { LBRI, 1, 1, 99 }, { NEXUS, 1, 1, 1 } } },
}
local PURPLE = {
  { 40, 45, { { SRAD, 2, 4, 100 } } },
  { 46, 50, { { LRAD, 2, 4, 100 } } },
  { 51, 55, { { SBRI, 2, 4, 100 } } },
  { 56, 60, { { NEXUS, 1, 1, 100 } } },
  { 61, 99, { { NEXUS, 1, 2, 100 } } },
}
D.GREEN, D.BLUE, D.PURPLE = GREEN, BLUE, PURPLE
local SKIP = { INVTYPE_TABARD = true, INVTYPE_BODY = true }

local function Info(id)
  local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  if not get then return nil end
  local name, _, quality, level, _, _, _, _, slot, _, sell, class = get(id)
  return name, tonumber(quality), tonumber(level), slot, tonumber(sell), tonumber(class)
end

-- The results for an item: a list of { item, least, most, percent }, false when it can be disenchanted but no source
-- says into what, nil when it can't be (or isn't loaded yet).
function D.Results(id)
  local name, quality, level, slot, _, class = Info(id)
  if not (name and quality and level) or (class ~= 2 and class ~= 4) or SKIP[slot] then return nil end
  local list = quality == 2 and GREEN or quality == 3 and BLUE or quality == 4 and PURPLE or nil
  if not list then return nil end
  for _, b in ipairs(list) do
    if level >= b[1] and level <= b[2] then
      if quality == 2 then return class == 2 and b[4] or b[3] end
      return b[3] or false
    end
  end
  return nil
end

-- What a material sells for: its usual price, else the last one seen.
function D.Price(id)
  local low, _, typical = MW.Item(id)
  if typical or low then return typical or low end
  if MW.History and MW.History.Get then local usual = MW.History.Get(id) return usual end
  return nil
end

-- { rows = { { item, least, most, percent, each } }, total = what one disenchant comes to on average (nil when a
-- result has no price), sell = the item's own price, vendor = what a vendor pays }; false when no source says;
-- nil when it can't be disenchanted.
function D.Of(id)
  local res = D.Results(id)
  if res == nil then return nil end
  if res == false then return false end
  local out, total = { rows = {} }, 0
  for _, r in ipairs(res) do
    local each = D.Price(r[1])
    out.rows[#out.rows + 1] = { r[1], r[2], r[3], r[4], each }
    if each and total then total = total + each * (r[2] + r[3]) / 2 * r[4] / 100 else total = nil end
  end
  out.total = total and math.floor(total + 0.5)
  out.sell = D.Price(id)
  local _, _, _, _, vendor = Info(id)
  out.vendor = (vendor and vendor > 0) and vendor or nil
  return out
end

-- The best of the three, and by how much over the next: "Disenchant", "Sell it" or "Vendor", and the gap; nil when
-- the disenchant isn't priced.
function D.Best(o)
  if not (o and o.total) then return nil end
  local opts = { { "Disenchant", o.total } }
  if o.sell then opts[#opts + 1] = { "Sell it", o.sell } end
  if o.vendor then opts[#opts + 1] = { "Vendor", o.vendor } end
  if #opts == 1 then return nil end
  table.sort(opts, function(a, b) return a[2] > b[2] end)
  return opts[1][1], opts[1][2] - opts[2][2]
end
