-- How many of an item are listed at each look (a scan, a search, the auction house's own list) and the lowest then,
-- kept a few days for the items another add-on follows (Craftwright's crafts list), by auction house. Craftwright
-- kept this itself (CraftwrightDB.supply) until the owner, 10 Dec 2026: "i think MW should record anything and push to
-- CW". Marketwright records it now, every look it takes, and Craftwright reads it (CW.Move).
--
--   Marketwright.Supply.Note(id, listed, lowest, t, key)   a look at it; follows it from then on. key: an auction
--                                                          house's (realm-faction), else the one in use
--   Marketwright.Supply.Of(id)                             its looks, oldest first: { { t, listed, lowest } }; nil
--   Marketwright.Supply.Prune(now)                         drops what's older than KEEP, every auction house's
local MW = Marketwright
local SU = {}
MW.Supply = SU

SU.KEEP = 3 * 86400   -- looks older than this are dropped
SU.MAX = 24           -- and no more than this many kept of an item
SU.GAP = 1800         -- kept looks are this far apart or more, but for the newest: at the auction house a look comes
--                       about once a minute, and until 11 Dec 2026 the newest 12 of those were all that was kept: 11
--                       minutes, so nothing was left for Craftwright to compare with over 6 hours or a day

local function Store(key)
  local DB = MarketwrightDB
  if type(DB) ~= "table" then return nil end
  local m
  if key then
    DB.markets = DB.markets or {}
    m = DB.markets[key]
    if not m then m = { days = {}, spans = {}, scans = {} } DB.markets[key] = m end
  else
    m = MW.Market()
  end
  if not m then return nil end
  m.supply = m.supply or {}
  return m.supply
end

function SU.Note(id, q, b, t, key)
  local s = Store(key)
  id, q, t = tonumber(id), tonumber(q), tonumber(t)
  if not (s and id and q and t) then return end
  local list = s[id] or {}
  local last = list[#list]
  if last and last[1] >= t then return end
  -- the newest look is always the last. It stays as a kept look only when it's SU.GAP after the one before it;
  -- else this one takes its place
  local prev = list[#list - 1]
  if prev and last[1] - prev[1] < SU.GAP then list[#list] = { t, q, b } else list[#list + 1] = { t, q, b } end
  while #list > SU.MAX or (list[1] and t - list[1][1] > SU.KEEP) do table.remove(list, 1) end
  s[id] = list
end

function SU.Of(id)
  local s = Store()
  local list = s and s[tonumber(id) or id]
  return list and list[1] and list or nil
end

function SU.Prune(now)
  local DB = MarketwrightDB
  for _, m in pairs(type(DB) == "table" and DB.markets or {}) do
    for id, l in pairs(type(m) == "table" and m.supply or {}) do
      if not l[#l] or now - l[#l][1] > SU.KEEP then m.supply[id] = nil end
    end
  end
end

-- every look Marketwright takes, for the items followed
MW.OnLook(function(ids)
  local s = Store()
  if not s then return end
  for id, e in pairs(ids or {}) do
    if s[id] and e.t then SU.Note(id, e.q or 0, e.b, e.t) end
  end
end, "supply")

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function() pcall(SU.Prune, MW.I.Now()) end)
