-- How an item's market is moving: how many are listed at each look (a scan, a search, the auction house's own list)
-- and the lowest price then, kept a few days for the things the money list shows. From that: what's listed on
-- average (for the turn: sales a day over that), whether it's being bought out fast (draining) or piling up, and
-- which way the price is going. Kept in CraftwrightDB.supply: { [item] = { { time, listed, lowest }, ... } }.
local _, CW = ...
local M = {}
CW.Move = M

M.KEEP = 3 * 86400     -- looks older than this are dropped
M.MAX = 12             -- and no more than this many kept of an item
M.RECENT = 6 * 3600    -- draining: against the first look in this long
M.DAY = 24 * 3600      -- piling up and the price: against the first look in this long
M.DRAIN = 0.25         -- draining: a quarter or more gone...
M.DRAIN_PACE = 2       -- ...at twice the usual day's sales or faster
M.PILE_DAYS = 3        -- piling up: more than this many days' sales listed...
M.RISE = 0.10          -- ...and 10% more than a day ago (and at least M.RISE_MIN more)
M.RISE_MIN = 3
M.PRICE = 0.05         -- the price is up or down: 5% or more

local function Store()
  local DB = CW.DB()
  if not DB then return nil end
  DB.supply = DB.supply or {}
  return DB.supply
end

-- A look at an item: how many listed, the lowest each (nil when none), at time t (server time).
function M.Note(id, q, b, t)
  local s = Store()
  if not (s and id and q and t) then return end
  local mw = rawget(_G, "Marketwright")
  if mw and mw.Neutral and mw.Neutral() then return end   -- a neutral auction house's supply isn't your faction's
  local list = s[id] or {}
  local last = list[#list]
  if last and last[1] >= t then return end
  list[#list + 1] = { t, q, b }
  while #list > M.MAX or (list[1] and t - list[1][1] > M.KEEP) do table.remove(list, 1) end
  s[id] = list
end

function M.Prune(now)
  local s = Store()
  if not s then return end
  for id, l in pairs(s) do
    if not l[#l] or now - l[#l][1] > M.KEEP then s[id] = nil end
  end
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
  local s = Store()
  local list = s and s[id]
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

-- Looks between money list refreshes (searches, the auction house's own list), for items already followed.
local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function()
  local mw = rawget(_G, "Marketwright")
  if mw and mw.OnLook then
    mw.OnLook(function(ids)
      local s = Store()
      if not s then return end
      for id, e in pairs(ids or {}) do
        if s[id] and e.t then M.Note(id, e.q or 0, e.b, e.t) end
      end
    end, "movement")
  end
  pcall(M.Prune, CW.Now())
  -- looks taken at a neutral auction house before Marketwright 0.7.14 told them apart: not your faction's supply
  if mw and mw.NeutralVisit then
    for id, l in pairs(Store() or {}) do
      local k = {}
      for _, p in ipairs(l) do if not mw.NeutralVisit(p[1]) then k[#k + 1] = p end end
      Store()[id] = k[1] and k or nil
    end
  end
end)
