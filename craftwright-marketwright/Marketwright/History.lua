-- Prices over time: for every item seen, its last lowest price and its usual price (an average of its typical price
-- day by day, over about two weeks). From Marketwright's own scans and searches, guildmates' scans, and the saved
-- history of other auction addons on this computer: Auctionator's and Auctioneer's. Never Hammerprice's (the owner,
-- 7 Dec 2026: "Yes, remove it"), and what came from it before is cleared (H.ClearHammerprice). It prices what
-- isn't listed right now, and goes to guildmates too (what they can't get from a scan: items not listed now).
--
--   Marketwright.History.Get(id)   usual price, last lowest, when last seen (nil if only an addon's average said so),
--                                   how many days it's from, where from; nil when never seen. The Forge's usual
--                                   price, when it has one from enough days ("forge")
--   Marketwright.History.Import()  read the other addons' history again (once a day on its own)

local MW = Marketwright
local I = MW.I
local H = {}
MW.History = H

local ALPHA = 2 / (14 + 1)   -- a 14-day exponential average, a step a day
local KEEP = 60 * 86400      -- an item not seen in this long is forgotten
H.ALPHA = ALPHA
local SHARE_EVERY = 12 * 3600
-- A time this far ahead of the clock is another PC's clock; further ahead it's wrong, and never kept: a last price
-- stamped ahead shut out every look of this copy's own until the clock passed it (as Sync's GotSnapshot allows).
local AHEAD = 300
-- Another source's usual price is taken only when it was last seen within this long of this copy's last look.
local STALE = 7 * 86400
local KIND, VERSION = "R", "1"

local function Store()
  local m = I.Market()
  m.hist = m.hist or {}
  return m.hist
end

-- A price seen at time t: the last lowest, and once a day a step of the usual price toward the typical one.
function H.Note(id, low, typical, t, s)
  if not (id and low and low > 0 and t) then return end
  typical = (typical and typical > 0) and typical or low
  s = s or Store()
  local r = s[id]
  if not r then s[id] = { l = low, t = t, a = typical, d = 1 } return end
  if r.t and t < r.t and r.t <= I.Now() + AHEAD then return end   -- a saved time ahead of the clock doesn't count
  if not r.a then
    r.a, r.d = typical, 1
  elseif not r.t or I.DayOf(t) ~= I.DayOf(r.t) then
    r.a = r.a + (typical - r.a) * ALPHA
    r.d = math.min((r.d or 0) + 1, 99)
  end
  r.l, r.t = low, t
end

-- Every item of a scan's snapshot ("id,lowest,listed,typical" lines), a little at a time.
function H.NoteSnapshot(items, at)
  if not (items and at) then return end
  local s = Store()   -- this auction house's, however long it takes
  I.Run("history", function(yield)
    local n = 0
    for id, low, typ in items:gmatch("(%d+),(%d+),%d+,(%d+)") do
      H.Note(tonumber(id), tonumber(low), tonumber(typ), at, s)
      n = n + 1
      if n % 400 == 0 then yield() end
    end
  end)
end

-- Another source's figures for an item: kept where it knows more. The newer last price wins; the usual price comes
-- from whichever has seen more days, unless it was last seen long before this copy's last look (STALE: a guildmate's
-- 40 days that ended 55 days ago replaced a fresh 10). A last price with a time ahead of the clock is left out. The
-- same figures twice change nothing. s: the history to write to (this auction house's, when not given).
local function Merge(id, l, t, a, d, src, s)
  s = s or Store()
  if t and t > I.Now() + AHEAD then l, t = nil, nil end
  if not (l or a) then return false end
  local r = s[id]
  if not r then
    s[id] = { l = l, t = t, a = a, d = d or 1, src = src }
    return true
  end
  local changed = false
  if l and t and (not r.t or t > r.t) then r.l, r.t, changed = l, t, true end
  if a and (not r.a or ((d or 0) > (r.d or 0) and (not r.t or (t and t >= r.t - STALE)))) then
    r.a, r.d, changed = a, d or 1, true
  end
  return changed
end
H.Merge = Merge

-- The usual price is the Forge's when it has one from enough days: two weeks (H.FORGE_ENOUGH), or as many as this
-- copy's own. It's worked out the same way from every copy's scans and sent to every copy (the collector's from its
-- brain, a guildmate's from the collector: MW.ForgeItems), so the two PCs and the guild see one usual price. Each
-- PC's own, from its own scans only, disagreed (the owner, 6 Dec 2026: "isnt the forge making the reports?? why
-- would either pc not have the right info"). The last lowest and when stay this copy's: its scans are the newest.
H.FORGE_ENOUGH = 14
function H.Get(id)
  id = tonumber(id) or id   -- the store is keyed by number
  local r = Store()[id]
  local items = MW.ForgeItems and MW.ForgeItems()
  local e = items and items[tonumber(id) or id]
  local fu = type(e) == "table" and tonumber(e.usual)
  local fd = type(e) == "table" and tonumber(e.udays) or 0
  if fu and fu > 0 and fd > 0 and (not (r and r.a) or fd >= math.min(r.d or 0, H.FORGE_ENOUGH)) then
    return math.floor(fu + 0.5), r and r.l, r and r.t, fd, "forge"
  end
  if not (r and (r.a or r.l)) then return nil end
  return math.floor((r.a or r.l) + 0.5), r.l, r.t, r.d or 0, r.src
end

---------------------------------------------------------------------------------------------------------------------
-- Other addons' saved history

-- What came from Hammerprice before it was dropped: every item it first priced, gone. Where it only changed a price
-- this copy already had, that's past telling apart, and the next scan of the item writes over it.
function H.ClearHammerprice()
  local d = I.DB()
  local n = 0
  for _, m in pairs(d and type(d.markets) == "table" and d.markets or {}) do
    for id, r in pairs(type(m) == "table" and type(m.hist) == "table" and m.hist or {}) do
      if type(r) == "table" and r.src == "hammerprice" then m.hist[id] = nil n = n + 1 end
    end
  end
  if n > 0 then I.Log("history: %d prices from Hammerprice cleared", n) end
  return n
end


-- Auctionator: each item's lowest price, day by day.
local function FromAuctionator(yield)
  local A = rawget(_G, "Auctionator")
  local db = A and A.Database
  local day0 = A and A.Constants and A.Constants.SCAN_DAY_0
  if not (db and type(db.db) == "table" and db.GetPriceHistory and day0) then return 0 end
  local n, seen = 0, 0
  local s, now = Store(), I.Now()   -- this auction house's, however long it takes
  for key in pairs(db.db) do
    local id = type(key) == "string" and key:match("^%d+$") and tonumber(key)
    if id then
      local ok, list = pcall(db.GetPriceHistory, db, key)
      if ok and type(list) == "table" and list[1] then
        -- newest first: the last price, and the average of up to two weeks of days
        local sum, days = 0, 0
        for i = 1, math.min(#list, 14) do
          local p = list[i].minSeen or list[i].maxSeen
          if p and p > 0 then sum, days = sum + p, days + 1 end
        end
        local last = list[1].minSeen or list[1].maxSeen
        -- stamped at the middle of Auctionator's day; a day still running, whose middle is ahead of the clock, at
        -- its start: never ahead, never newer than a look of this copy's own since, and the same at every import
        local t = tonumber(list[1].rawDay) and (tonumber(list[1].rawDay) * 86400 + day0 + 43200)
        if t and t > now then t = t - 43200 end
        if days > 0 and Merge(id, last, t, sum / days, days, "auctionator", s) then n = n + 1 end
      end
      seen = seen + 1
      if yield and seen % 50 == 0 then yield() end
    end
  end
  return n
end

-- Auctioneer: its market price for each item crafting uses or makes, and each item already known. No dates: it only
-- fills items nothing else has priced.
local function FromAuctioneer(yield)
  local A = rawget(_G, "AucAdvanced")
  local get = A and A.API and A.API.GetMarketValue
  if not get then return 0 end
  local ids, seen = {}, {}
  for key in (MW.CraftItems or ""):gmatch("%d+") do
    local id = tonumber(key)
    if not seen[id] then seen[id] = true ids[#ids + 1] = id end
  end
  local s, n = Store(), 0
  for i, id in ipairs(ids) do
    if not s[id] then
      local link = (C_Item and C_Item.GetItemInfo and select(2, C_Item.GetItemInfo(id)))
        or ("|cffffffff|Hitem:" .. id .. ":0:0:0:0:0:0:0|h[" .. id .. "]|h|r")
      local ok, v, count = pcall(get, link)
      if ok and type(v) == "number" and v > 0 then
        if Merge(id, nil, nil, v, 1, "auctioneer", s) then n = n + 1 end
      end
    end
    if yield and i % 100 == 0 then yield() end
  end
  return n
end

local Share
function H.Import(done)
  if H.importing or MW.Neutral() then return end   -- the other addons' history is your faction's
  H.importing = true
  local got = {}
  I.Run("history import", function(yield)
    got.auctionator = FromAuctionator(yield)
    got.auctioneer = FromAuctioneer(yield)
  end, function(ok)
    H.importing = false
    local total = (got.auctionator or 0) + (got.auctioneer or 0)
    I.Log("history: from Auctionator %d, Auctioneer %d items", got.auctionator or 0, got.auctioneer or 0)
    local d = I.DB()
    if d then d.historyAt = I.Now() end
    if total > 0 then
      MW.Changed()
      if Share then Share(true) end
    end
    if done then done(ok, got) end
  end)
end

---------------------------------------------------------------------------------------------------------------------
-- With guildmates: what a scan doesn't carry, the items not listed now (their last price and usual price).

local function NotListed()
  local m = I.Market()
  local listed = {}
  for id in (m.items or ""):gmatch("(%d+),%d+,%d+,%d+") do listed[tonumber(id)] = true end
  return listed
end

function H.Text()
  local now, listed = I.Now(), NotListed()
  local lines = { MW.MarketKey() .. "\t" .. VERSION }
  for id, r in pairs(Store()) do
    if not listed[id] and (not r.t or (now - r.t < KEEP and r.t <= now + AHEAD)) and (r.a or r.l) then
      lines[#lines + 1] = id .. "," .. math.floor(r.l or 0) .. "," .. math.floor(r.t or 0) .. ","
        .. math.floor(r.a or 0) .. "," .. (r.d or 0)
    end
  end
  return table.concat(lines, "\n")
end

local heard = false
Share = function(force)
  local d = I.DB()
  if not (d and MW.Sync and MW.Sync.On()) then return false end
  if not force and d.historySent and I.Now() - d.historySent < SHARE_EVERY then return false end
  if heard then return false end
  d.historySent = I.Now()
  MW.Sync.Send(KIND, "history", H.Text)
  I.Log("history: sent prices of items not listed now")
  return true
end
H.Share = Share

local function Got(sender, text)
  heard = true
  local head, rest = text:match("^([^\n]*)\n?(.*)$")
  local market, version = (head or ""):match("^([^\t]*)\t?(.*)$")
  if market ~= MW.MarketKey() or version ~= VERSION then return end
  local n = 0
  for id, l, t, a, d in (rest or ""):gmatch("(%d+),(%d+),(%d+),(%d+),(%d+)") do
    l, t, a = tonumber(l), tonumber(t), tonumber(a)
    -- seen during a neutral auction house visit by an older copy: not this market's
    if (MW.Neutral() or not MW.NeutralVisit(t)) and Merge(tonumber(id), l > 0 and l or nil, t > 0 and t or nil, a > 0 and a or nil, math.min(tonumber(d) or 1, 99), "guild") then n = n + 1 end
  end
  I.Log("history: %s sent prices of %d items we didn't have", sender, n)
  if n > 0 then MW.Changed() end
end

-- Forget what hasn't been seen in two months. A time saved ahead of the clock (before Merge refused them): up to a
-- day ahead was Auctionator's midday stamp, brought back to now; further is a wrong time, and the record goes.
function H.Prune()
  local now, s = I.Now(), Store()
  for id, r in pairs(s) do
    if r.t and (now - r.t > KEEP or r.t > now + 86400) then s[id] = nil
    elseif r.t and r.t > now + AHEAD then r.t = now end
  end
end

---------------------------------------------------------------------------------------------------------------------
-- A floor bought out: from one look at the house's list to the next (a sweep's, H.RESET_GAP or less apart), half or
-- more of what was listed gone at once, far more than sells in that time, and the lowest now twice what it was or
-- more. Someone bought the cheap ones, usually to put them back up dearer. Still counted as sales by the Forge (the
-- owner, 6 Dec 2026: "it is real sales even if an investment"), and shown, because "if it is happening for sure though
-- or appears to be that is the kind of signal we want to be able to catch and display".
--   Marketwright.History.Reset(id)   { t, from, to, gone, before } while it's a day old or less and the lowest is
--                                    still H.RESET_HOLD times what it was; else nil
-- A sweep's counts wobble (a tenth or so either way, analyze.py's Runecloth), so a fall of half, with the price
-- doubled, is well clear of it.
H.RESET_GAP = 10 * 60
H.RESET_PRICE = 2
H.RESET_GONE = 0.5
H.RESET_MIN = 50      -- units gone, at least
H.RESET_PACE = 10     -- times what sells in the gap, at least, when sales a day are known
H.RESET_KEEP = 86400
H.RESET_HOLD = 1.5
local lastB, lastQ, lastT, lastKey = {}, {}, {}, nil   -- each item's last look this session (flat: a sweep is 7,000)

local function Resets()
  local m = I.Market()
  if not m then return nil end
  m.resets = m.resets or {}
  return m.resets
end

-- part: a sweep's added page, which holds only its own rows. Gear sold in versions can have some on each page, so
-- an item met again in the same sweep adds to what the pages before had and keeps the lower price: page two alone
-- read as most of it gone at a higher price.
local seen = {}
function H.Looked(ids, at, part)
  at = at or I.Now()
  local key = MW.MarketKey and MW.MarketKey()
  if key ~= lastKey then lastB, lastQ, lastT, lastKey = {}, {}, {}, key seen = {} end
  if not part then seen = {} end
  for id, e0 in pairs(ids) do
    local e, was = e0, seen[id]
    if part and was then e = { b = math.min(e0.b, was.b), q = (e0.q or 0) + was.q } end
    seen[id] = { b = e.b, q = e.q or 0 }
    local b0, q0, t0 = lastB[id], lastQ[id], lastT[id]
    if b0 and e.b >= b0 * H.RESET_PRICE and at - t0 <= H.RESET_GAP then
      local gone = q0 - (e.q or 0)
      if gone >= H.RESET_MIN and gone >= q0 * H.RESET_GONE then
        local per = MW.SoldPerDay and MW.SoldPerDay(id)
        if not (per and per > 0) or gone >= H.RESET_PACE * per * math.max(at - t0, 60) / 86400 then
          local s = Resets()
          if s then
            for k, r in pairs(s) do if at - r.t > H.RESET_KEEP then s[k] = nil end end
            s[id] = { t = at, from = b0, to = e.b, gone = gone, before = q0 }
            I.Log("bought out: item %d, %d of %d at %d gone, lowest now %d", id, gone, q0, b0, e.b)
          end
        end
      end
    end
    lastB[id], lastQ[id], lastT[id] = e.b, e.q or 0, at
  end
end

function H.Reset(id)
  local s = Resets()
  local r = s and s[tonumber(id) or id]
  if not r or I.Now() - r.t > H.RESET_KEEP then return nil end
  local low = MW.Item(id)
  if low and low < r.from * H.RESET_HOLD then return nil end   -- back down: undercut, the moment's over
  return r
end

if MW.OnBrowseAll then MW.OnBrowseAll(function(ids, part) H.Looked(ids, nil, part) end, "resets") end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function()
  if MW.Sync and MW.Sync.Register then
    MW.Sync.Register(KIND, Got)
    -- a guildmate logged in: one of us sends what we know of items not listed now (a while after, once a day)
    MW.Sync.OnHello(function()
      heard = false
      C_Timer.After(20 + math.random() * 20, function() Share(false) end)
    end)
  end
  -- other addons' history: after they've loaded theirs, once a day
  C_Timer.After(30, function()
    local d = I.DB()
    if not d then return end
    H.Prune()
    H.ClearHammerprice()
    if not d.historyAt or I.Now() - d.historyAt > 86400 then H.Import() end
  end)
end)
