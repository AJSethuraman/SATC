-- How an item's market is moving: how many are listed at each look (a scan, a search, the auction house's own list)
-- and the lowest price then, kept a few days for the things the money list shows. From that: what's listed on
-- average (for the turn: sales a day over that), whether it's being bought out fast (draining) or piling up, and
-- which way the price is going. Marketwright records the looks (Marketwright.Supply), by auction house; Craftwright
-- kept them itself in CraftwrightDB.supply until 10 Dec 2026, and what it kept is handed to Marketwright once.
local _, CW = ...
local M = {}
CW.Move = M

M.RECENT = 6 * 3600    -- draining: against the first look in this long
M.DAY = 24 * 3600      -- piling up and the price: against the first look in this long
M.DRAIN = 0.25         -- draining: a quarter or more gone...
M.DRAIN_PACE = 2       -- ...at twice the usual day's sales or faster
M.PILE_DAYS = 3        -- piling up: more than this many days' sales listed...
M.RISE = 0.10          -- ...and 10% more than a day ago (and at least M.RISE_MIN more)
M.RISE_MIN = 3
M.PRICE = 0.05         -- the price is up or down: 5% or more

local function Supply()
  local mw = rawget(_G, "Marketwright")
  return mw and mw.Supply
end

-- A look at an item: how many listed, the lowest each (nil when none), at time t (server time). Marketwright keeps
-- it, under the auction house in use, and follows the item from then on.
function M.Note(id, q, b, t)
  local su = Supply()
  if su then su.Note(id, q, b, t) end
end

-- The first look within `span` before the last one.
local function Since(list, span)
  local last = list[#list]
  for _, p in ipairs(list) do
    if last[1] - p[1] <= span then return p end
  end
  return last
end

-- What an item's looks say, given how many sell a day (nil: not known):
-- { listed, avg (listed on average over the kept looks), looks, gone (fewer since the first look in M.RECENT),
--   goneSpan (seconds), rise (more than the first look in M.DAY), riseSpan, price ("up", "down" or nil), priceWas,
--   flag ("drain", "pile" or nil) }; nil with no looks.
function M.Of(id, perDay)
  local su = Supply()
  local list = su and su.Of(id)
  if not (list and list[1]) then return nil end
  local last = list[#list]
  local out = { listed = last[2], low = last[3], looks = #list }
  local sum = 0
  for _, p in ipairs(list) do sum = sum + p[2] end
  out.avg = sum / #list
  local r0 = Since(list, M.RECENT)
  if r0 ~= last and last[1] - r0[1] >= 600 then
    out.gone, out.goneSpan, out.goneFrom = r0[2] - last[2], last[1] - r0[1], r0[2]
    local pace = out.gone / out.goneSpan * 86400
    if r0[2] > 0 and out.gone >= r0[2] * M.DRAIN and (not perDay or pace >= M.DRAIN_PACE * perDay) then
      out.flag, out.pace = "drain", pace
    end
  end
  local d0 = Since(list, M.DAY)
  if d0 ~= last and last[1] - d0[1] >= 3600 then
    out.rise, out.riseSpan = last[2] - d0[2], last[1] - d0[1]
    local rising = out.rise >= M.RISE_MIN and last[2] >= d0[2] * (1 + M.RISE)
    if not out.flag and rising and perDay and perDay > 0 and last[2] / perDay > M.PILE_DAYS then out.flag = "pile" end
    if d0[3] and last[3] and d0[3] > 0 then
      local ch = last[3] / d0[3] - 1
      if ch >= M.PRICE then out.price = "up" elseif ch <= -M.PRICE then out.price = "down" end
      out.priceWas, out.priceSpan = d0[3], last[1] - d0[1]
    end
  end
  return out
end

-- What Craftwright kept itself (CraftwrightDB.supply), handed to Marketwright once, as your faction's: looks taken at
-- a neutral auction house before Marketwright 0.7.14 told them apart are left behind.
function M.HandOver()
  local DB, su, mw = CW.DB(), Supply(), rawget(_G, "Marketwright")
  if not (DB and DB.supply and su and mw and mw.HomeKey) then return end
  local key = mw.HomeKey()
  for id, l in pairs(DB.supply) do
    for _, p in ipairs(type(l) == "table" and l or {}) do
      if not (mw.NeutralVisit and mw.NeutralVisit(p[1])) then su.Note(id, p[2], p[3], p[1], key) end
    end
  end
  DB.supply = nil
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function() pcall(M.HandOver) end)
