-- Marketwright: your own auction house data.
--
-- A full scan when you open the auction house (the game allows one about every 15 minutes per account, and only
-- while the auction house is open), read a little a frame so the game doesn't stall. From each scan:
--   prices   every item's lowest buyout each, how many are listed, and a market value (the median of the cheapest
--            15% of what's listed)
--   sales    how many of each item sold since the scan before: units of listings that had more than 12 hours left and
--            are gone a few hours later were bought (a lot bought in part: just the part), unless their seller listed
--            them again (cancelled to undercut).
--            Kept by day for 30 days, so the numbers firm up the more you scan.
-- Any full scan counts, whoever asked for it (Hammerprice's too). Scans Hammerprice saved before Marketwright was
-- installed are read once for their sales.
--
-- Other addons: Marketwright.Item(id), Marketwright.SoldPerDay(id, days), Marketwright.Status(),
-- Marketwright.OnUpdate(fn).

local MW = {}
Marketwright = MW

-- The look (Kit.lua) is the guild add-ons' shared kit, a copy of guild-addons/kit/Kit.lua that names no add-on. It
-- publishes itself as MarketwrightKit; the other files and Craftwright reach it as Marketwright.Kit, which binds it
-- here on first use: the theme in MarketwrightDB.theme, window sizes in MarketwrightDB.scales, errors in /mw log.
setmetatable(MW, { __index = function(t, k)
  if k ~= "Kit" then return nil end
  local kit = rawget(_G, "MarketwrightKit")
  if type(kit) ~= "table" then return nil end
  rawset(t, "Kit", kit)
  local function Theme()
    local db = MW.I and MW.I.DB and MW.I.DB()
    if type(db) ~= "table" then return nil end
    if type(db.theme) ~= "table" then db.theme = {} end
    return db.theme
  end
  kit.Bind({
    get = function()
      local s = Theme()
      if s then return s.name, s.main, s.accent end
    end,
    -- a listed theme keeps the custom colours saved before it, for the next time Custom is picked
    set = function(name, main, accent)
      local s = Theme()
      if not s then return end
      s.name = name
      if name == "Custom" then s.main, s.accent = main, accent end
    end,
    log = function(text) if MW.Log then MW.Log("%s", text) end end,
    scales = function()
      local db = MarketwrightDB
      if type(db) ~= "table" then return nil end
      if type(db.scales) ~= "table" then db.scales = {} end
      return db.scales
    end,
  })
  return kit
end })

local DAY = 86400
local KEEP_DAYS = 30
local COOLDOWN = 15 * 60
-- An ask for a full scan the server never answers: the game counts its 15 minutes only from a scan it answered
-- (warcraft.wiki.gg, C_AuctionHouse.ReplicateItems: "a 15 min account-wide throttle between each successful
-- call"), so after this long with no list it's asked for again, up to this many times. On 6 Dec 2026 one ask in
-- three got no answer, and each cost 15 minutes without a scan.
MW.SCAN_ANSWER = 90
MW.SCAN_RETRIES = 2
local MIN_GAP = 15 * 60          -- scans closer than this add little
local MAX_GAP = 11 * 3600        -- a listing with 12+ hours left can't run out between two scans this close
local LONG_GAP = 2 * 3600        -- from this far apart, a listing with 2-12 hours left could have run out too
local BUDGET = 8                 -- milliseconds of work a frame
local MARKET_SHARE = 0.15        -- typical price: the median of the cheapest 15% of what's listed

local DB
local S = { ahOpen = false, reading = false, listeners = {}, lookers = {}, allLookers = {}, lookLabel = {} }

-- The typical price of a list of { each, quantity }: the median, by quantity, of the cheapest 15% of what's listed.
-- Not the median of everything (listings parked at many times the price pull that up), not the lowest (one cheap
-- listing can be bait). Sorts `units`.
local function Typical(units)
  table.sort(units, function(x, y) return x[1] < y[1] end)
  local listed = 0
  for _, u in ipairs(units) do listed = listed + u[2] end
  local want = math.max(1, math.floor(listed * MARKET_SHARE + 0.5))
  local half, got = want / 2, 0
  for _, u in ipairs(units) do
    got = got + u[2]
    if got >= half then return u[1] end
  end
  return units[#units] and units[#units][1]
end
MW.S = S

local function Now() return GetServerTime and GetServerTime() or time() end
-- Days are your days: midnight to midnight where you are (Ohio's evening is still Friday, not Saturday as it is by
-- the server's clock). A day's number is days since 1970 on your calendar.
local function Offset(t)
  local l, u = date("*t", t), date("!*t", t)
  local d = l.yday - u.yday
  if d > 1 then d = -1 elseif d < -1 then d = 1 end   -- across New Year
  return ((d * 24 + l.hour - u.hour) * 60 + l.min - u.min) * 60
end
local function DayOf(t) return math.floor((t + Offset(t)) / DAY) end
MW.DayOf = DayOf
local HourWeights, Weighed   -- how busy each hour of the day is (with the sales, below)
-- Chat lines go to the chat tab named in DB.chatTab ("SI" unless set: /mw chat <tab>), else the main one.
function MW.ChatFrame(name)
  name = (name or "SI"):lower()
  for i = 1, (NUM_CHAT_WINDOWS or 10) do
    local n = GetChatWindowInfo and GetChatWindowInfo(i)
    local f = rawget(_G, "ChatFrame" .. i)
    if n and n:lower() == name and f and f.AddMessage then return f end
  end
end
local function Out(line)
  local f = MW.ChatFrame(DB and DB.chatTab)
  if f then f:AddMessage(line) else print(line) end
end
MW.Out = Out
local function Say(msg) Out("|cff6cc7ffMarketwright:|r " .. msg) end

-- Master switch (DB.off; on for every save until turned off). Off: no scan starts, the auction house's own list and
-- searches don't tell anyone (MW.OnLook), no tooltip lines (Hammerprice's tooltip comes back), no charts from clicks,
-- nothing shared with guildmates. Prices already saved stay readable, so Craftwright still plans from them. Restore.lua's
-- one-time data fix still runs at login: it only repairs saved data.
function MW.On() return not (DB and DB.off) end

-- Whether a full scan starts when the auction house opens, until you choose with /mw auto. (A copy built with it
-- off has false here: it's off there even where an earlier copy had it on, unless you've chosen since.)
local AUTO_SCAN_DEFAULT = true
MW.Say = Say

-- The log: this session's last 200 lines for /mw log, and the last MW.LOG_KEEP kept across reloads and logins in
-- MarketwrightDB.log (about 200 KB at most), each with its date, a line marking where each session starts.
local LOG = {}
MW.LOG_KEEP = 2000
function MW.LogTrim(t, keep)
  if #t <= keep then return t end
  local out = {}
  for i = #t - keep + 1, #t do out[#out + 1] = t[i] end
  return out
end
local function Log(fmt, ...)
  local ok, line = pcall(string.format, fmt, ...)
  line = date("%m-%d %H:%M:%S ") .. (ok and line or tostring(fmt))
  LOG[#LOG + 1] = line
  if #LOG > 250 then LOG = MW.LogTrim(LOG, 200) end
  if DB then
    DB.log = DB.log or {}
    DB.log[#DB.log + 1] = line
    -- trimmed a few hundred at a time, not a line at a time
    if #DB.log > MW.LOG_KEEP + 200 then DB.log = MW.LogTrim(DB.log, MW.LOG_KEEP) end
  end
  if DB and DB.debug then Out("|cff888888MW|r " .. line) end
end
MW.Log = Log

function MW.Money(c)
  if not c then return "?" end
  c = math.floor(c + 0.5)
  -- a loss: before 6 Dec 2026 floor and % made -12g 55s "45s"
  if c < 0 then return "-" .. MW.Money(-c) end
  local g, s, k = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
  if g >= 100 then return (BreakUpLargeNumbers and BreakUpLargeNumbers(g) or tostring(g)) .. "g" end
  if g > 0 then return s > 0 and (g .. "g " .. s .. "s") or (g .. "g") end
  if s > 0 then return k > 0 and (s .. "s " .. k .. "c") or (s .. "s") end
  return k .. "c"
end

-- Money with its g, s and c in the coins' colours, for tooltips: "23g 50s" with a gold g and a silver s.
MW.COIN = { g = "ffd700", s = "c7c7cf", c = "eda55f" }
function MW.CoinMoney(c)
  return (MW.Money(c):gsub("(%d)([gsc])", function(d, u) return d .. "|cff" .. MW.COIN[u] .. u .. "|r" end))
end
-- A side note in a tooltip value, grey: "(20 listed)"
function MW.Grey(s) return "|cff9a9a9e" .. s .. "|r" end

local function Ago(t)
  local d = math.max(0, Now() - t)
  if d < 90 then return "just now" end
  if d < 5400 then return math.floor(d / 60 + 0.5) .. " min ago" end
  if d < 2 * DAY then return math.floor(d / 3600 + 0.5) .. " hours ago" end
  return math.floor(d / DAY + 0.5) .. " days ago"
end
MW.Ago = Ago
MW.LogLines = function() return LOG end

local function Commas(n)
  return BreakUpLargeNumbers and BreakUpLargeNumbers(n) or tostring(n)
end
MW.Commas = Commas

---------------------------------------------------------------------------------------------------------------------
-- Saved data, by auction house (realm and faction)

-- Your faction's auction house: your characters, lots, sales and bank are kept under it.
local function HomeKey()
  return (GetRealmName and GetRealmName() or "") .. "-" .. (UnitFactionGroup and UnitFactionGroup("player") or "")
end

-- The auction house whose prices are in use: your faction's, or a neutral one (Booty Bay, Gadgetzan, Everlook: both
-- sides, listings of their own) from opening it until you leave its zone.
local function MarketKey()
  return S.neutral or HomeKey()
end

MW.MarketKey, MW.HomeKey = MarketKey, HomeKey
MW.FORGE_HRS = 2   -- hours of watching before the tooltip shows the Forge's sales a day
MW.FORGE_STALE = 3 * 86400   -- a guildmate's copy of the Forge's figures, set aside after this long
function MW.Neutral() return S.neutral ~= nil end

local function Market()
  if not DB then return nil end
  local key = MarketKey()
  DB.markets = DB.markets or {}
  local m = DB.markets[key]
  if not m then
    m = { days = {}, spans = {}, scans = {} }
    DB.markets[key] = m
  end
  return m
end
MW.Market = Market

-- A scan's rows as text, compressed when the client can: "id,count,buyout,timeLeft,owner" a line.
local function Pack(csv)
  local enc = C_EncodingUtil
  if enc and enc.CompressString and enc.EncodeBase64 then
    local ok, out = pcall(function() return enc.EncodeBase64(enc.CompressString(csv)) end)
    if ok and type(out) == "string" then return "deflate+base64", out end
  end
  return "csv", csv
end

local function Unpack(encoding, data)
  if encoding == "csv" then return data end
  if encoding == "deflate+base64" then
    local enc = C_EncodingUtil
    if not (enc and enc.DecodeBase64 and enc.DecompressString) then return nil end
    local ok, out = pcall(function() return enc.DecompressString(enc.DecodeBase64(data)) end)
    if ok and type(out) == "string" then return out end
  end
  return nil
end

---------------------------------------------------------------------------------------------------------------------
-- Day by day, for charts: each day's prices (its latest scan, yours or a guildmate's: every item's lowest and typical,
-- packed) for 8 days; and each day's sales (counted between scans, below).
--
--   Marketwright.PriceOn(id, day)   lowest, typical that day (nil: no scan that day)
--   Marketwright.SalesDay(id, day)  sold, hours of scans that day
--   Marketwright.Today()            today's day number (days since 1970, your calendar)

local DAILY_DAYS = 8   -- a week on the charts, and today
local INTRA_KEEP = 80 * 3600   -- through the day too: the newest scan of each 3 hours, for the last 80
local INTRA_SLOT = 3 * 3600
local LOOKS_MAX = 40           -- and each search of an item, as many
local dailyCache = {}

local function NoteDaily(items, at)
  local m = Market()
  if not (m and items and at) then return end
  m.daily = m.daily or {}
  m.intra = m.intra or {}
  local d = DayOf(at)
  local e = m.daily[d]
  local slot = math.floor(at / INTRA_SLOT)
  local s = m.intra[slot]
  local forDay = not e or (e.t or 0) < at
  local forSlot = Now() - at <= INTRA_KEEP and (not s or (s.t or 0) < at)
  if forDay or forSlot then
    local lines, n = {}, 0
    for id, low, typ in items:gmatch("(%d+),(%d+),%d+,(%d+)") do
      n = n + 1
      lines[n] = id .. "," .. low .. "," .. typ
    end
    local enc, data = Pack(table.concat(lines, "\n"))
    if forDay then
      m.daily[d] = { t = at, enc = enc, data = data }
      dailyCache[d] = nil
    end
    if forSlot then m.intra[slot] = { t = at, enc = enc, data = data } end
  end
  for day in pairs(m.daily) do
    if d - day >= DAILY_DAYS then m.daily[day] = nil dailyCache[day] = nil end
  end
  for k, x in pairs(m.intra) do if Now() - (x.t or 0) > INTRA_KEEP then m.intra[k] = nil end end
end
MW.NoteDaily = NoteDaily

function MW.PriceOn(id, day)
  local m = Market()
  local e = m and m.daily and m.daily[day]
  if not e then return nil end
  local t = dailyCache[day]
  if not t or t.at ~= e.t then
    t = { at = e.t, items = {} }
    for iid, low, typ in (Unpack(e.enc, e.data) or ""):gmatch("(%d+),(%d+),(%d+)") do
      t.items[tonumber(iid)] = { tonumber(low), tonumber(typ) }
    end
    dailyCache[day] = t
  end
  local p = t.items[tonumber(id) or id]
  if p then return p[1], p[2] end
end

-- An item's sales counted on a day: units, the day's scanned hours weighed by how busy they are, and the plain hours.
-- A day's worth: units / weighed hours * 24.
function MW.SalesDay(id, day)
  local m = Market()
  local e = m and m.days and m.days[day]
  if not e then return 0, 0, 0 end
  return e.s and e.s[tonumber(id) or id] or 0, Weighed(e, HourWeights(m, 14)), e.h or 0
end

function MW.Today() return DayOf(GetServerTime and GetServerTime() or time()) end

---------------------------------------------------------------------------------------------------------------------
-- Prices: the latest scan, every item

local itemsCache, itemsCacheAt
-- { [id] = { lowest each, listed, market value } } from the latest scan
local function Items()
  local m = Market()
  if not (m and m.items) then return {} end
  if itemsCache and itemsCacheAt == m.scanAt then return itemsCache end
  local out = {}
  for line in m.items:gmatch("[^\n]+") do
    local id, b, q, v, near = line:match("^(%d+),(%d+),(%d+),(%d+),?(%d*)")
    if id then out[tonumber(id)] = { tonumber(b), tonumber(q), tonumber(v), tonumber(near) } end
  end
  itemsCache, itemsCacheAt = out, m.scanAt
  return out
end

-- An item at the latest look (a full scan, or a search of it that's newer): lowest buyout each, how many listed,
-- market value, when, and how many others sell it near the lowest (from the latest full scan; nil when it didn't say
-- who sells). Not listed then: nil, 0, nil, when. Never seen: nil.
local Look
function MW.Item(id)
  local m = Market()
  if not m then return nil end
  id = tonumber(id) or id
  local b, q, v, t, near = Look(m, id)
  -- the auction house's own list, when you've looked since: its lowest and how many are up
  local br = m.browsed and m.browsed[id]
  if br and (not t or br.t > t) then
    if near == nil and m.scanAt then local e = Items()[id] near = e and e[4] end
    -- the typical price is an older look's: one under the list's lowest now is out of date, and the lowest stands in
    return br.b, br.q, (v and v >= br.b) and v or br.b, br.t, near
  end
  return b, q, v, t, near
end

Look = function(m, id)
  local se = m.searched and m.searched[id]
  if se and (not m.scanAt or se.t >= m.scanAt) then
    local e = m.scanAt and Items()[id]
    if (se.q or 0) > 0 then return se.b, se.q, se.v, se.t, e and e[4] end
    return nil, 0, nil, se.t
  end
  if not m.scanAt then return nil end
  local e = Items()[id]
  if e then return e[1], e[2], e[3], m.scanAt, e[4] end
  return nil, 0, nil, m.scanAt
end

-- What the auction house's own list shows (a name typed in its search box, a category opened): each thing's lowest
-- price and how many are up, as of now. Only commodities and things that come one to an auction, where that lowest is
-- a price each. It has none of the listings a search has, so the typical price stays the scan's or the search's
-- (MW.Item: unless that's under the list's lowest).
-- Where a sweep's time goes, for the log at its end (MW.SweepWork): each page's rows and milliseconds, and each
-- listener's share. The owner, 6 Dec 2026: "I notice some lag and slowdown when I'm doing CW and scans".
local clock = rawget(_G, "debugprofilestop") or function() return 0 end
local work
local function Work() work = work or { pages = 0, ms = 0, worst = 0, by = {} } return work end
local function Timed(label, fn, ...)
  local t = clock()
  pcall(fn, ...)
  local w = Work()
  w.by[label] = (w.by[label] or 0) + clock() - t
end

-- The log line for a sweep's work, and a fresh count. nil when no page came.
function MW.SweepWork()
  local w = work
  work = nil
  if not w or w.pages == 0 then return nil end
  local parts = {}
  for label, ms in pairs(w.by) do parts[#parts + 1] = { label, ms } end
  table.sort(parts, function(a, b) return a[2] > b[2] end)
  local by = {}
  for _, e in ipairs(parts) do by[#by + 1] = ("%s %d"):format(e[1], math.floor(e[2] + 0.5)) end
  return ("sweep work: %d pages, rows a page %d to %d, %d ms in all, worst page %d ms (%s)"):format(w.pages,
    w.first or 0, w.last or 0, math.floor(w.ms + 0.5), math.floor(w.worst + 0.5), table.concat(by, ", "))
end

-- part: results are only the rows a new page added; without it they're the whole list so far
function MW.NoteBrowse(results, part)
  if not MW.On() then return end
  local m = Market()
  if not (m and results) then return end
  local t0 = clock()
  local w = Work()
  w.pages = w.pages + 1
  w.first = w.first or #results
  w.last = #results
  local seen, n = {}, 0
  -- the list now on show, by item and version: a page added (part) joins what its earlier pages held, so gear whose
  -- versions fall on different pages keeps the lowest of them all and counts them all. The whole list starts it over.
  if not part or not S.browse or S.browse.m ~= m then S.browse = { m = m, ids = {} } end
  local list = S.browse.ids
  -- every item in the list, as the game gives it, for the Forge's record (MW.OnBrowseAll): the prices below keep only
  -- what the game has told us about, and on 6 Dec that was about 800 of 7,073 items, a different 800 each sweep
  local all = {}
  for _, r in ipairs(results) do
    local id = r.itemKey and r.itemKey.itemID
    if id and (r.totalQuantity or 0) > 0 and (r.minPrice or 0) > 0 then
      local e = all[id]
      if e then
        e.q = e.q + r.totalQuantity
        if r.minPrice < e.b then e.b = r.minPrice end
      else
        all[id] = { b = r.minPrice, q = r.totalQuantity }
      end
    end
  end
  w.by.prices = (w.by.prices or 0) + clock() - t0
  if next(all) then for _, fn in ipairs(S.allLookers) do Timed(S.lookLabel[fn] or "?", fn, all, part) end end
  local t1 = clock()
  for _, r in ipairs(results) do
    local key = r.itemKey
    local id = key and key.itemID
    if id and (r.totalQuantity or 0) > 0 and (r.minPrice or 0) > 0 then
      local info = C_AuctionHouse.GetItemKeyInfo and C_AuctionHouse.GetItemKeyInfo(key)
      local each = info and info.isCommodity
      if not each and info then each = C_Item and C_Item.GetItemMaxStackSizeByID and C_Item.GetItemMaxStackSizeByID(id) == 1 end
      if each then
        -- gear: its exact version ("of the Monkey", its item level) is what a search has to ask for; the cheapest
        local k = not (info and info.isCommodity) and { itemID = id, itemLevel = key.itemLevel, itemSuffix = key.itemSuffix,
          battlePetSpeciesID = key.battlePetSpeciesID } or nil
        -- a version met again (the whole list sent once more before a page) takes the place of itself
        local ver = k and ((key.itemLevel or 0) .. ":" .. (key.itemSuffix or 0) .. ":" .. (key.battlePetSpeciesID or 0)) or 0
        local vers = list[id]
        if not vers then vers = {} list[id] = vers end
        local e = vers[ver]
        if e then e.b, e.q, e.k = r.minPrice, r.totalQuantity, k else vers[ver] = { b = r.minPrice, q = r.totalQuantity, k = k } end
        if not seen[id] then seen[id] = true n = n + 1 end
      end
    end
  end
  if n == 0 then
    w.by.prices = w.by.prices + clock() - t1
    local ms = clock() - t0
    w.ms, w.worst = w.ms + ms, math.max(w.worst, ms)
    return
  end
  m.browsed = m.browsed or {}
  S.keys = S.keys or {}
  local at = Now()
  for id in pairs(seen) do
    local b, q, k = nil, 0, nil
    for _, v in pairs(list[id]) do
      q = q + v.q
      if not b or v.b < b then b, k = v.b, v.k end
    end
    if k then S.keys[id] = k end
    local e = { b = b, q = q, t = at }
    seen[id] = e
    m.browsed[id] = e
  end
  w.by.prices = w.by.prices + clock() - t1
  for _, fn in ipairs(S.lookers) do Timed(S.lookLabel[fn] or "?", fn, seen, "browse") end
  local ms = clock() - t0
  w.ms, w.worst = w.ms + ms, math.max(w.worst, ms)
end
-- fn(ids, kind) when prices come in from a look at the auction house: the house's own list ("browse") or a search of
-- one item ("search"); ids = { [itemID] = { b, q, t } }
-- label: a word for the sweep's work log ("flips", "record")
function MW.OnLook(fn, label) S.lookers[#S.lookers + 1] = fn S.lookLabel[fn] = label end
-- fn(ids) with every item in each answer to the house's own list, whatever the game has told us about it:
-- ids = { [itemID] = { b = lowest, q = listed } }
function MW.OnBrowseAll(fn, label) S.allLookers[#S.allLookers + 1] = fn S.lookLabel[fn] = label end

-- This PC's newest search of an item at this auction house: { b = lowest, q = how many listed, v = typical, t = when },
-- or nil. Read it, don't change it.
function MW.Searched(id)
  local m = Market()
  return m and m.searched and m.searched[tonumber(id) or id] or nil
end

-- The newest full scan this copy holds, as it had an item: lowest, how many listed, typical, when, and whose scan
-- (yours, or a guildmate's that came by sync). Listed 0 and no prices when that scan didn't have the item; nil with
-- no scan. The scan alone: MW.Item gives the newest of it and your searches.
function MW.Scanned(id)
  local m = Market()
  if not (m and m.scanAt) then return nil end
  local e = Items()[tonumber(id) or id]
  if e then return e[1], e[2], e[3], m.scanAt, m.from end
  return nil, 0, nil, m.scanAt, m.from
end

-- A search of one item (MW.AH): its listings { price each, qty }, cheapest first or not. Kept a week.
function MW.NoteSearch(id, listings)
  local m = Market()
  if not (m and id) then return end
  m.searched = m.searched or {}
  local units, listed = {}, 0
  for _, l in ipairs(listings or {}) do
    if (l.price or 0) > 0 and (l.qty or 0) > 0 then
      units[#units + 1] = { l.price, l.qty }
      listed = listed + l.qty
    end
  end
  if listed == 0 then
    m.searched[id] = { q = 0, t = Now() }
    if MW.On() then for _, fn in ipairs(S.lookers) do pcall(fn, { [id] = m.searched[id] }, "search") end end
    return
  end
  local typical = Typical(units)
  m.searched[id] = { b = math.floor(units[1][1] + 0.5), q = listed, v = math.floor(typical + 0.5), t = Now() }
  -- for the charts: each search, kept as long as the scans through the day
  m.looks = m.looks or {}
  local looks = m.looks[id] or {}
  looks[#looks + 1] = { Now(), m.searched[id].b, m.searched[id].v }
  while looks[1] and (Now() - looks[1][1] > INTRA_KEEP or #looks > LOOKS_MAX) do table.remove(looks, 1) end
  m.looks[id] = looks
  for k, l in pairs(m.looks) do if not l[#l] or Now() - l[#l][1] > INTRA_KEEP then m.looks[k] = nil end end
  if MW.History then MW.History.Note(id, m.searched[id].b, m.searched[id].v, Now()) end
  if MW.On() then for _, fn in ipairs(S.lookers) do pcall(fn, { [id] = m.searched[id] }, "search") end end
end

---------------------------------------------------------------------------------------------------------------------
-- Sales

-- The Forge's figures for this auction house: { [id] = { sold, hrs, hrs_close, est, ... } }, from its own answer
-- (MarketwrightBrain, on the gaming PC) or, on a guildmate's copy, as the collector last sent them (DB.forge, kept by
-- MW.Record). nil when there are none.
function MW.ForgeItems()
  local key = MarketKey()
  local br = MW.Brain
  local mine = br and type(br.markets) == "table" and br.markets[key]
  if type(mine) == "table" and next(mine) then return mine end
  local f = DB and type(DB.forge) == "table" and DB.forge[key]
  -- a guildmate's copy: set aside once 3 days old (the collector not playing), rather than used for ever
  if type(f) == "table" and type(f.items) == "table" and next(f.items) and Now() - (tonumber(f.at) or 0) <= MW.FORGE_STALE then
    return f.items
  end
  return nil
end

-- When the Forge's figures in use (MW.ForgeItems) were made, epoch seconds: the brain's, or the guildmate's copy's.
-- nil when there are none in use or they carry no time.
function MW.ForgeAt()
  local items = MW.ForgeItems()
  if not items then return nil end
  local br = MW.Brain
  local mine = br and type(br.markets) == "table" and br.markets[MarketKey()]
  if mine == items then return tonumber(br.at) end
  local f = DB and type(DB.forge) == "table" and DB.forge[MarketKey()]
  return f and f.items == items and tonumber(f.at) or nil
end

-- "6 days old" once the figures in use are over MW.FORGE_OLD old, else nil. The gaming PC uses its own figures at
-- any age (the owner, 11 Dec 2026: keep them and every cap, but say how old they are past 3 days).
MW.FORGE_OLD = 3 * 86400
function MW.ForgeOld()
  local at = MW.ForgeAt()
  if not at or Now() - at <= MW.FORGE_OLD then return nil end
  local d = math.floor((Now() - at) / DAY)
  return d .. (d == 1 and " day old" or " days old")
end

-- One item's Forge figure: sales a day, hours watched, the share from long gaps. nil (and the hours so far) until
-- MW.FORGE_HRS hours of watching are behind it.
function MW.ForgeSold(id)
  local items = MW.ForgeItems()
  local e = items and items[tonumber(id) or id]
  if type(e) ~= "table" or not tonumber(e.sold) then return nil, e and tonumber(e.hrs) or 0 end
  local hrs = tonumber(e.hrs) or 0
  if hrs < MW.FORGE_HRS then return nil, hrs end
  return tonumber(e.sold), hrs, tonumber(e.est) or 0
end

-- The highest price an item really sold at in the last day, as the Forge saw it: at least 1 in 10 of the day's
-- sales went at it or higher (analyze.paid). nil when the Forge has none for it.
function MW.ForgePaid(id)
  local items = MW.ForgeItems()
  local e = items and items[tonumber(id) or id]
  local p = type(e) == "table" and tonumber(e.paid)
  return p and p > 0 and p or nil
end

-- One item's sales each hour, as the Forge counted them: t0 (the first hour's start, epoch seconds, a UTC hour) and
-- an array of MW.FORGE_HOURS counts, oldest first. nil when the Forge sent none for it (it sends them only for items
-- that sell 1 or more a day, and the guild's copy of its figures carries none) or they don't read right. The array
-- is kept for the next call: read it, don't change it. Kept per item until the brain changes (another table, or a
-- new `at`) or the figures come from another table. The brain's field: h = "t0:n1,n2,...,n168" (docs/forge-link.md).
MW.FORGE_HOURS = 168
do
  local cache = { got = {} }

  local function Parse(h)
    if type(h) ~= "string" then return nil end
    local t0, rest = h:match("^(%d+):(.*)$")
    t0 = tonumber(t0)
    if not t0 or t0 % 3600 ~= 0 then return nil end
    local counts = {}
    for v in (rest .. ","):gmatch("([^,]*),") do
      if not (v:match("^%d+$") or v:match("^%d+%.%d+$")) then return nil end
      counts[#counts + 1] = tonumber(v)
      if #counts > MW.FORGE_HOURS then return nil end
    end
    if #counts ~= MW.FORGE_HOURS then return nil end
    return { t0 = t0, counts = counts }
  end

  function MW.ForgeHours(id)
    local items = MW.ForgeItems()
    if not items then return nil end
    local br = MW.Brain
    local at = br and br.at
    if cache.items ~= items or cache.brain ~= br or cache.at ~= at then
      cache.items, cache.brain, cache.at, cache.got = items, br, at, {}
    end
    id = tonumber(id) or id
    local got = cache.got[id]
    if got == nil then
      local e = items[id]
      got = type(e) == "table" and Parse(e.h) or false
      cache.got[id] = got
    end
    if not got then return nil end
    local e = items[id]
    return got.t0, got.counts, type(e) == "table" and tonumber(e.hrs) or nil
  end
end

-- How this auction house's last MW.FORGE_HOURS hours were watched, the same hours as MW.ForgeHours: t0 and an array of
-- marks, oldest first: 2 scans close together (sales read as they went), 1 only a long gap between scans (sales
-- mostly unseen), 0 nobody scanning. nil without the Forge's own brain (a guildmate's copy, or a Forge from before
-- 8 Dec 2026) or when it doesn't read right. The brain's field: covers = { [market] = "t0:2210..." } (docs/forge-link.md).
do
  local cache = {}
  function MW.ForgeCover()
    local br = MW.Brain
    local c = br and type(br.covers) == "table" and br.covers[MarketKey()]
    if type(c) ~= "string" then return nil end
    if cache.text ~= c then
      local t0, digits = c:match("^(%d+):([012]+)$")
      t0 = tonumber(t0)
      local marks
      if t0 and t0 % 3600 == 0 and #digits == MW.FORGE_HOURS then
        marks = {}
        for k = 1, #digits do marks[k] = tonumber(digits:sub(k, k)) end
      end
      cache.text, cache.t0, cache.marks = c, marks and t0, marks
    end
    if not cache.marks then return nil end
    return cache.t0, cache.marks
  end
end

-- The seconds of each of those hours the Forge read as they went: scans 20 minutes or less apart, and for an item it
-- searched closely those searches too. t0 and an array of MW.FORGE_HOURS, oldest first, 0 to 3600 each: the item's
-- own when the Forge sent one (its field hw = "t0:s1,...,s168", only for an item its searches watched at other times
-- than the scans did), else its market's (the brain's watched = { [market] = "t0:s1,...,s168" }). nil without them (a
-- guildmate's copy, a Forge from before 9 Dec 2026) or when they don't read right. Read it, don't change it.
-- MW.ForgeBusy(): how busy each UTC hour of the day is there, 24 of them from midnight, 1 the usual (the brain's
-- busy = { [market] = "w0,...,w23" }), or nil. With the two the item page works a whole day out from the part of it
-- that was watched (8 Dec 2026, Mageweave Cloth: "how does this have 2k sales monday? that would be a giant
-- fluctuation": Monday was 46 minutes of close scans, Sunday 6.6 hours).
do
  local function Parse(text, n, most)
    if type(text) ~= "string" then return nil end
    local t0, rest = text:match("^(%d+):(.*)$")
    if n == 24 then t0, rest = 0, text end
    t0 = tonumber(t0)
    if not t0 or t0 % 3600 ~= 0 then return nil end
    local out = {}
    for v in (rest .. ","):gmatch("([^,]*),") do
      if not (v:match("^%d+$") or v:match("^%d+%.%d+$")) then return nil end
      out[#out + 1] = tonumber(v)
      if #out > n or out[#out] > most then return nil end
    end
    if #out ~= n then return nil end
    return { t0 = t0, list = out }
  end

  local cache = {}   -- by the text read: { text, got }
  local function Read(key, text, n, most)
    local c = cache[key]
    if not c or c.text ~= text then
      c = { text = text, got = Parse(text, n, most) or false }
      cache[key] = c
    end
    return c.got or nil
  end

  function MW.ForgeWatched(id)
    local br = MW.Brain
    if type(br) ~= "table" then return nil end
    local items = MW.ForgeItems()
    local e = items and items[tonumber(id) or id]
    local got
    if type(e) == "table" and e.hw ~= nil then
      got = Read("item", e.hw, MW.FORGE_HOURS, 3600)
    else
      got = Read("market", type(br.watched) == "table" and br.watched[MarketKey()], MW.FORGE_HOURS, 3600)
    end
    if not got then return nil end
    return got.t0, got.list
  end

  function MW.ForgeBusy()
    local br = MW.Brain
    local got = type(br) == "table" and Read("busy", type(br.busy) == "table" and br.busy[MarketKey()], 24, 100)
    return got and got.list or nil
  end
end

-- One item's day by day, as the Forge saw it in full scans: an array of { day, typical, listed } (day: a UTC day number,
-- epoch seconds / 86400; typical and listed the middle of that day's scans, nil where it had none), oldest first, and
-- how many are listed now (the newest full scan that had it). nil when the Forge sent none: the brain's field is
-- d = "day:typical:listed,..." (docs/forge-link.md). Kept like MW.ForgeHours: read it, don't change it.
do
  local cache = { got = {} }

  local function Parse(d)
    if type(d) ~= "string" or d == "" then return nil end
    local out = {}
    for day, p, n in (d .. ","):gmatch("(%d+):(%d*):(%d*),") do
      out[#out + 1] = { tonumber(day), tonumber(p), tonumber(n) }
      if #out > 31 then return nil end
    end
    if #out == 0 then return nil end
    return out
  end

  function MW.ForgeDays(id)
    local items = MW.ForgeItems()
    if not items then return nil end
    local br = MW.Brain
    local at = br and br.at
    if cache.items ~= items or cache.brain ~= br or cache.at ~= at then
      cache.items, cache.brain, cache.at, cache.got = items, br, at, {}
    end
    id = tonumber(id) or id
    local got = cache.got[id]
    if got == nil then
      local e = items[id]
      got = type(e) == "table" and Parse(e.d) or false
      cache.got[id] = got
    end
    local e = items[id]
    return got or nil, type(e) == "table" and tonumber(e.listed) or nil
  end
end

-- One item's price at each full scan the Forge has of today and yesterday: an array of { t, typical, listed }, oldest
-- first (listed nil when the Forge didn't say: `sn`, beside `s`), or nil when it sent none (an older Forge). The brain's field is s = "t0:p,m:p,m:,..." (docs/forge-link.md): t0 the
-- first scan's time, m each later one's minutes after it, p left empty when it's the price of the scan before. It's
-- what shows a day's path, not only its middle: whether a price held, swung, or is one scan's reading.
do
  local cache = { got = {} }

  local function Parse(s, sn)
    if type(s) ~= "string" or s == "" then return nil end
    local out, t0, prev = {}, nil, nil
    for a, p in (s .. ","):gmatch("(%d+):(%d*),") do
      local t
      if not t0 then t0 = tonumber(a) t = t0 else t = t0 + 60 * tonumber(a) end
      local price = tonumber(p) or prev
      if not price then return nil end
      out[#out + 1] = { t, price }
      prev = price
      if #out > 200 then return nil end
    end
    if #out == 0 then return nil end
    -- how many each had listed: one for each, empty when the same as the one before; left off when it doesn't fit
    if type(sn) == "string" and sn ~= "" then
      local ns, k, last, ok = {}, 0, nil, true
      for v in (sn .. ","):gmatch("([^,]*),") do
        if v ~= "" and not v:match("^%d+$") then ok = false break end
        k = k + 1
        if k > #out then ok = false break end
        last = tonumber(v) or last
        ns[k] = last
      end
      if ok and k == #out then for i, q in ipairs(out) do q[3] = ns[i] end end
    end
    return out
  end

  function MW.ForgeScans(id)
    local items = MW.ForgeItems()
    if not items then return nil end
    local br = MW.Brain
    local at = br and br.at
    if cache.items ~= items or cache.brain ~= br or cache.at ~= at then
      cache.items, cache.brain, cache.at, cache.got = items, br, at, {}
    end
    id = tonumber(id) or id
    local got = cache.got[id]
    if got == nil then
      local e = items[id]
      got = type(e) == "table" and Parse(e.s, e.sn) or false
      cache.got[id] = got
    end
    return got or nil
  end
end

-- How many of an item sell in a day, and how many hours of watching that's from. Once the Forge has figures for this
-- auction house, only the Forge's (MW.ForgeSold): comparing full scans 15 minutes or more apart counts every listing
-- cancelled or run out as sold, and on 6 Dec said Blinding Powder sold 9,214 a day. The owner: "I don't want to keep
-- making these huge sales assumptions when they're clearly not true". Before then, Marketwright's own count from scans.
function MW.SoldPerDay(id, days)
  if MW.ForgeItems() then
    local sold, hrs = MW.ForgeSold(id)
    return sold, hrs
  end
  return MW.ScanSoldPerDay(id, days)
end

-- Marketwright's own count: over the last `days` days (default 14), from the gaps between full scans, and how many
-- hours of scans that's from. nil (and the hours) with under an hour of scans.
function MW.ScanSoldPerDay(id, days)
  local m = Market()
  if not m then return nil, 0 end
  id = tonumber(id) or id
  days = days or 14
  local today = DayOf(Now())
  local sold, hours, weighed = 0, 0, 0
  local w = HourWeights(m, days)
  for d = today - days + 1, today do
    local e = m.days[d]
    if e then
      hours = hours + (e.h or 0)
      weighed = weighed + Weighed(e, w)
      sold = sold + (e.s and e.s[id] or 0)
    end
  end
  if hours < 1 or weighed <= 0 then return nil, hours end
  -- sales an hour scanned, weighed by how busy those hours are, over a whole day
  return sold / weighed * 24, hours
end

---------------------------------------------------------------------------------------------------------------------
-- How far a sales figure can be trusted: what it rests on, and the reasons to be careful with it

MW.EV = {
  BURST = 0.5,      -- one gap between scans holding half the sales counted or more...
  BURST_MIN = 5,    -- ...and at least this many
  FEW_HOURS = 20,   -- under about a day of scans
  THIN = 5,         -- this many listed or fewer
  SNIPE = 1.3,      -- the lowest 30% or more higher after a gap of many sales, with some still listed
  RISE = 0.5,       -- listings up by half or more since the many sales (and by at least RISE_MIN)...
  RISE_MIN = 10,
  RISE_SOLD = 0.25, -- ...while what sold since is under a quarter of that rise
  LOOK_MIN = 5,     -- a gap's lowest and listed are kept for the items it counted this many sales of
  NEAR = 6 * 3600,  -- the scan kept through the day nearest before and after a gap: no further away than this
}

-- A scan's prices text (Items' lines: "id,lowest,listed,..."): an item's lowest and listed, 0, 0 when not listed.
function MW.EvLine(text, id)
  if not text then return nil end
  local at = ("\n" .. text):find("\n" .. id .. ",", 1, true)
  if not at then return 0, 0 end
  local b, q = text:match("^(%d+),(%d+)", at + #tostring(id) + 1)
  return tonumber(b) or 0, tonumber(q) or 0
end

-- At a scan's sales: the lowest and how many listed before and after the gap, for the items it counted several sales
-- of. Kept on the gap's pair as its own field ("id:lowA:qA:lowB:qB,..."), which guildmates' copies don't carry.
function MW.PairLook(before, after, sold)
  if not (before and after and sold) then return nil end
  local parts = {}
  for id, n in pairs(sold) do
    if n >= MW.EV.LOOK_MIN then
      local la, qa = MW.EvLine(before, id)
      local lb, qb = MW.EvLine(after, id)
      parts[#parts + 1] = id .. ":" .. la .. ":" .. qa .. ":" .. lb .. ":" .. qb
    end
  end
  return #parts > 0 and table.concat(parts, ",") or nil
end

-- Every gap between scans kept (yours and guildmates'), each once: copies of the same hours heard from two people
-- overlap, and the first kept stands for both. { { a, b, sold = { [id] = n }, look = { [id] = { lowA, qA, lowB, qB } } } },
-- oldest first. Read again only when the pairs change.
function MW.EvGaps()
  local m = Market()
  if not m then return {} end
  local n, last = 0, 0
  for _, pr in pairs(m.pairs or {}) do n = n + 1 if (pr.b or 0) > last then last = pr.b end end
  local key = n .. ":" .. last
  local c = S.evGaps
  if c and c.m == m and c.key == key then return c.list end
  local all = {}
  for _, pr in pairs(m.pairs or {}) do
    if pr.a and pr.b and pr.b > pr.a then all[#all + 1] = pr end
  end
  table.sort(all, function(x, y) if x.a ~= y.a then return x.a < y.a end return x.b < y.b end)
  local list = {}
  for _, pr in ipairs(all) do
    local dup = false
    for _, g in ipairs(list) do
      local over = math.min(g.b, pr.b) - math.max(g.a, pr.a)
      if over > 0.5 * (pr.b - pr.a) then dup = true break end
    end
    if not dup then
      local text = Unpack(pr.enc, pr.data)
      local look = {}
      for id, la, qa, lb, qb in (pr.look or ""):gmatch("(%d+):(%d+):(%d+):(%d+):(%d+)") do
        look[tonumber(id)] = { tonumber(la), tonumber(qa), tonumber(lb), tonumber(qb) }
      end
      list[#list + 1] = { a = pr.a, b = pr.b, sold = MW.I.SoldFromText(text), look = look }
    end
  end
  S.evGaps = { m = m, key = key, list = list }
  return list
end

-- The lowest of an item in the scan kept through the day nearest before t (dir -1) or after it (1), within MW.EV.NEAR.
function MW.EvNear(id, t, dir)
  local m = Market()
  local best
  for _, e in pairs(m and m.intra or {}) do
    local d = (e.t - t) * dir
    if d >= 0 and d <= MW.EV.NEAR and (not best or d < (best.t - t) * dir) then best = e end
  end
  if not best then return nil end
  -- the last few read, kept: a money list asks about the same gaps for many items
  S.evIntra = S.evIntra or {}
  local text
  for _, c in ipairs(S.evIntra) do if c.e == best then text = c.text end end
  if not text then
    text = Unpack(best.enc, best.data)
    if not text then return nil end
    table.insert(S.evIntra, 1, { e = best, text = text })
    while #S.evIntra > 4 do table.remove(S.evIntra) end
  end
  local at = ("\n" .. text):find("\n" .. id .. ",", 1, true)
  if not at then return 0 end
  return tonumber(text:match("^(%d+)", at + #tostring(id) + 1)) or 0
end

-- "18-minute gap", "3-hour gap"
function MW.EvGapWords(sec)
  local min = math.floor(sec / 60 + 0.5)
  if min < 90 then return min .. "-minute gap" end
  return math.floor(sec / 3600 + 0.5) .. "-hour gap"
end

-- Whether an item's sales a day (MW.SoldPerDay) rests on thin evidence. nil when it's fine (or there's no figure);
-- else { causes = { { key, text } }, line }, the causes in this order:
--   burst   most of the count came from one gap between scans (one buyer, or a reseller clearing cheap listings)
--   few     under about a day of scans so far
--   gone    listings went up a lot after the sales while little sold: gone isn't always sold (cancelled, expired)
--   thin    only a handful listed: the price is whatever one seller asks
--   sniped  in the gap of many sales the cheap ones went and the rest sat: reselling, not use
function MW.SalesEvidence(id, days)
  local m = Market()
  id = tonumber(id) or id
  if not (m and id) then return nil end
  days = days or 14
  if MW.ForgeItems() then return nil end   -- the Forge's figure: none of these causes is about it
  local perDay, hours = MW.SoldPerDay(id, days)
  if not perDay then return nil end
  local E = MW.EV
  local today = DayOf(Now())
  local total = 0
  for d = today - days + 1, today do
    local e = m.days[d]
    if e and e.s then total = total + (e.s[id] or 0) end
  end
  local from = Now() - days * DAY
  local top
  for _, g in ipairs(MW.EvGaps()) do
    local n = g.sold[id] or 0
    if g.b > from and n > 0 and (not top or n > top.n) then top = { n = n, g = g } end
  end
  local causes = {}
  local function add(key, text) causes[#causes + 1] = { key = key, text = text } end
  total = math.max(math.floor(total + 0.5), top and top.n or 0)
  local burst = top and top.n >= E.BURST_MIN and top.n >= E.BURST * total
  if burst then
    add("burst", top.n .. " of " .. total .. " came from one " .. MW.EvGapWords(top.g.b - top.g.a)
      .. " (one buyer or a reseller?)")
  end
  if hours < E.FEW_HOURS then
    local h = hours < 10 and (math.floor(hours * 10 + 0.5) / 10) or math.floor(hours + 0.5)
    if h == math.floor(h) then h = math.floor(h) end
    add("few", "only " .. h .. (h == 1 and " hour" or " hours") .. " of scans so far")
  end
  local _, q = MW.Item(id)
  local look = top and top.g.look[id]
  if burst and look and q then
    local qb = look[4]
    local since = 0
    for _, g in ipairs(MW.EvGaps()) do if g.a >= top.g.b then since = since + (g.sold[id] or 0) end end
    local rise = q - qb
    if rise >= E.RISE_MIN and rise >= qb * E.RISE and since <= rise * E.RISE_SOLD then
      add("gone", "listings went from " .. qb .. " to " .. q .. " while " .. (since == 0 and "none" or ("only " .. since))
        .. " sold: gone isn't always sold, and cancelled or expired ones look the same")
    end
  end
  if q and q > 0 and q <= E.THIN then
    add("thin", "only " .. q .. " listed, so the price is whatever one seller asks")
  end
  if burst then
    local la, lb = look and look[1], look and look[3]
    if not (la and la > 0 and lb and lb > 0) then
      la, lb = MW.EvNear(id, top.g.a, -1), MW.EvNear(id, top.g.b, 1)
    end
    if la and lb and la > 0 and lb > 0 and lb >= la * E.SNIPE then
      add("sniped", "the cheap ones went at once (lowest " .. MW.Money(la) .. ", then " .. MW.Money(lb)
        .. ") while the rest sat: reselling, not use")
    end
  end
  if #causes == 0 then return nil end
  local texts = {}
  for i, c in ipairs(causes) do texts[i] = c.text end
  return { causes = causes, line = "Sales estimate, use with care: " .. table.concat(texts, "; ") .. "." }
end

-- What's saved: latest scan's time, its auctions, items; hours of scans counted for sales and on how many days (last
-- `days`, default 14).
function MW.Status(days)
  local m = Market()
  if not m then return nil, 0, 0, 0, 0 end
  days = days or 14
  local today = DayOf(Now())
  local hours, n = 0, 0
  for d = today - days + 1, today do
    local e = m.days[d]
    if e and (e.h or 0) > 0 then hours, n = hours + e.h, n + 1 end
  end
  return m.scanAt, m.auctions or 0, m.itemCount or 0, hours, n
end

function MW.OnUpdate(fn) S.listeners[#S.listeners + 1] = fn end

local function Changed()
  for _, fn in ipairs(S.listeners) do pcall(fn) end
end
MW.Changed = Changed

-- This character, as the guild channel names it ("Name-Realm"; just the name where the realm has none, as on Forever).
-- WoW Forever names a character in full on the guild channel and roster ("Jesus Macy"), while the game's UnitName
-- gives only the first name ("Jesus"), and first names repeat across players. The owner, 6 Dec 2026: "wow forever
-- always uses full names so we might as well too". The full name is learned from the guild roster (matched by the
-- character's GUID) or from our own guild messages coming back (Sync), and kept by GUID (MarketwrightDB.fullNames).
-- Until it's known: the first name.
local function StripRealm(n) return (tostring(n or ""):gsub("%-.*$", "")) end
MW.StripRealm = StripRealm
function MW.FullName()
  local guid = UnitGUID and UnitGUID("player")
  return DB and DB.fullNames and guid and DB.fullNames[guid] or nil
end
function MW.Me()
  local name = MW.FullName() or (UnitName and UnitName("player")) or "?"
  local realm = (GetNormalizedRealmName and GetNormalizedRealmName()) or ""
  if realm == "" then return name end
  return name .. "-" .. realm
end
-- Whether a name (a seller, a sender) is this character: its full name, or the first name the game uses for it.
function MW.IsMe(name)
  local n = StripRealm(name)
  if n == "" then return false end
  return n == StripRealm(MW.Me()) or n == (UnitName and UnitName("player") or "")
end

-- Learned: kept, and what was kept under the first name folded into the full one (MW.Fold), here and in anything
-- listening (MW.OnRenamed: Craftwright). A name that doesn't start with the game's first name for this character is
-- someone else's and isn't taken.
local renamed = {}
function MW.OnRenamed(fn) renamed[#renamed + 1] = fn end
function MW.LearnFullName(name, how)
  name = StripRealm(name)
  local guid = UnitGUID and UnitGUID("player")
  local first = UnitName and UnitName("player") or ""
  if not (DB and guid and name ~= "") then return false end
  if first ~= "" and name ~= first and name:sub(1, #first + 1) ~= first .. " " then return false end
  DB.fullNames = DB.fullNames or {}
  if DB.fullNames[guid] == name then return false end
  DB.fullNames[guid] = name
  Log("this character is %s in full (%s)", name, how or "?")
  MW.Fold({ first }, name)
  return true
end

-- What's kept by character under any of olds (first names), folded into new (the full name): your characters' record
-- (MarketwrightDB.chars) and the flips you hold (flipBook.held). A record under both: the full name's kept, with what
-- only the other had. Flips held under both: added up, then no more than you have (bags, bank, mail): until 6 Dec
-- 2026 a second copy of the name ("The-", carried over from Craftwright) kept 112 Shadow Silk sold long since.
function MW.Fold(olds, new)
  if not (DB and new and new ~= "") then return end
  local function each(t, fn)
    if type(t) ~= "table" then return end
    for _, o in ipairs(olds) do
      for _, k in ipairs({ o, o .. "-" }) do
        if k ~= new and o ~= "" and t[k] ~= nil then fn(t, k) t[k] = nil end
      end
    end
  end
  each(DB.chars, function(t, k)
    if t[new] == nil then t[new] = t[k]
    elseif type(t[new]) == "table" and type(t[k]) == "table" then
      for f, v in pairs(t[k]) do if t[new][f] == nil then t[new][f] = v end end
    end
  end)
  local book = DB.flips and DB.flips.flipBook or DB.flipBook
  local held = book and book.held
  local moved = false
  each(held, function(t, k)
    t[new] = t[new] or {}
    for id, h in pairs(t[k]) do
      local to = t[new][id] or { n = 0, paid = 0 }
      to.n, to.paid = to.n + (h.n or 0), to.paid + (h.paid or 0)
      t[new][id] = to
    end
    moved = true
  end)
  if moved and new == StripRealm(MW.Me()) and MW.Inventory and MW.Inventory.Has then   -- what you have: this character only
    for id, h in pairs(held[new]) do
      local bags, bank, mail = MW.Inventory.Has(id)
      local have = (bags or 0) + (bank or 0) + (mail or 0)
      if h.n > have then
        Log("flip book: %d of %d held, the rest gone", have, id)
        if have <= 0 then held[new][id] = nil
        else h.paid, h.n = h.paid * have / h.n, have end
      end
    end
  end
  for _, fn in ipairs(renamed) do pcall(fn, olds, new) end
end

-- The guild roster: this character's line, found by its GUID, names it in full.
function MW.FullNameFromRoster()
  local guid = UnitGUID and UnitGUID("player")
  if not (guid and GetNumGuildMembers and GetGuildRosterInfo) then return false end
  for i = 1, GetNumGuildMembers() or 0 do
    local info = { GetGuildRosterInfo(i) }
    if info[17] == guid and info[1] then return MW.LearnFullName(info[1], "the guild roster") end
  end
  return false
end

-- Rows of a scan in text form: { [id] = { count, buyout, timeLeft, owner, ... } } (4 a listing). owners: whether the
-- text has them. Yields as it goes.
local function ParseRows(csv, yield)
  local rows, n, owners = {}, 0, false
  for id, count, buyout, tl, owner in csv:gmatch("\n(%d+)[%d:%-]*,(%d+),(%d+),[%d]*,?(%d),?([^\n]*)") do
    if buyout ~= "0" and count ~= "0" then   -- bid only (no buyout): no price to go by, and never bought outright
    local iid = tonumber(id)
    local r = rows[iid]
    if not r then r = {} rows[iid] = r end
    local k = #r
    r[k + 1], r[k + 2], r[k + 3], r[k + 4] = tonumber(count), tonumber(buyout), tonumber(tl), owner
    if owner ~= "" then owners = true end
    end
    n = n + 1
    if yield and n % 3000 == 0 then yield() end
  end
  return rows, owners
end

-- Units of each item bought between two scans. Forever's scans don't say who sells, so this works from what the
-- listings themselves show:
--   1. A listing still up whole (same seller, quantity, buyout) wasn't bought. Matched so its time left can only have
--      gone down: of two alike, the one still up with over 12 hours left is the one that had them.
--   2. A listing gone, with a fresh one (very long left) of the same seller and quantity at the same or a lower price
--      each, was cancelled and listed again, not bought. (It can hide a sale when someone else happens to list that
--      quantity cheaper: it errs low.)
--   3. A lot bought in part (91 of 6,000 shot) leaves its rest up at the same price each: only the 91 count, whatever
--      its time left (running out takes a whole listing).
--   4. A whole listing gone that couldn't have run out by the second scan (very long left; long too when the scans
--      are under 2 hours apart) was bought.
--   5. Under 2 hours apart: a whole listing gone that could have run out was bought when something dearer was bought
--      too: buyers take the cheapest first. At the price of what was bought or dearer: it ran out, as far as anyone can
--      tell.
--      2 hours apart or more: it counts by how likely it was bought rather than ran out: the share of the item's
--      listings that couldn't run out that were bought (leaning on the whole market's where the item has few), as a
--      steady chance an hour, over the time it could have been up.
--   6. A bid-only listing (no buyout) can't be bought outright: never a sale here.
-- owners: both scans say who sells. A seller with more up now at a price than before listed again.
-- A listing gone after a long stretch, that could have run out: the chance it was bought, not run out. q: the share of
-- listings sure to be up all stretch that were bought, taken as a steady chance an hour. Its time left (this client: 1
-- under 30 minutes, 2 up to 2 hours, 3 up to 12, 4 over 12 and up to 48; a client counting from 0 is one lower) is
-- spread evenly over its band: up for the shorter of that and the stretch, it was bought in that time or ran out.
local BANDS = { { 0, 0.5 }, { 0.5, 2 }, { 2, 12 }, { 12, 48 } }
local function BoughtIfGone(tl, gapSec, veryLong, q)
  if q <= 0 then return 0 end
  local band = BANDS[math.max(1, math.min(4, (tl or 0) + 4 - (veryLong or 4)))]
  local G = gapSec / 3600
  local rate = -math.log(1 - math.min(q, 0.999)) / G
  local bought, gone = 0, 0
  for k = 1, 8 do
    local T = band[1] + (band[2] - band[1]) * (k - 0.5) / 8
    local b = 1 - math.exp(-rate * math.min(T, G))
    bought, gone = bought + b, gone + (T < G and 1 or b)
  end
  return gone > 0 and bought / gone or 0
end

-- The chance a listing that could have run out was still up at a moment somewhere in the stretch (spread evenly).
local function StillUp(tl, gapSec, veryLong)
  local band = BANDS[math.max(1, math.min(4, (tl or 0) + 4 - (veryLong or 4)))]
  local G, up = gapSec / 3600, 0
  for k = 1, 8 do
    local T = band[1] + (band[2] - band[1]) * (k - 0.5) / 8
    for j = 1, 8 do if G * (j - 0.5) / 8 < T then up = up + 1 end end
  end
  return up / 64
end

local function Sold(prev, cur, gapSec, veryLong, owners, yield)
  local minTl = gapSec < 2 * 3600 and (veryLong - 1) or veryLong
  local function Who(o) return owners and o or "" end
  local function EachKey(count, buyout) return string.format("%.3f", buyout / math.max(1, count)) end
  local function Each(list, i) return list[i + 1] / math.max(1, list[i]) end
  local sold, n = {}, 0
  local long = gapSec >= LONG_GAP
  local pending, mFrac, mLots = {}, 0, 0   -- a long stretch: items left to finish, and the market's sure lots bought
  for id, pr in pairs(prev) do
    local cr = cur[id] or {}
    -- every listing that couldn't run out counts toward the market's share bought, gone or not
    local sureLots = 0
    if long then
      for i = 1, #pr, 4 do
        if (pr[i + 1] or 0) > 0 and (pr[i] or 0) > 0 and (pr[i + 2] or 0) >= minTl then sureLots = sureLots + 1 end
      end
      mLots = mLots + sureLots
    end
    -- 1. still up whole
    local pg, cg = {}, {}
    local stayMin   -- the cheapest listing up the whole stretch (whole, or the rest of one bought from)
    for i = 1, #pr, 4 do
      if (pr[i + 1] or 0) > 0 and (pr[i] or 0) > 0 then
        local k = Who(pr[i + 3]) .. "|" .. pr[i] .. "|" .. pr[i + 1]
        pg[k] = pg[k] or {}
        table.insert(pg[k], i)
      end
    end
    for j = 1, #cr, 4 do
      if (cr[j] or 0) > 0 then
        local k = Who(cr[j + 3]) .. "|" .. cr[j] .. "|" .. (cr[j + 1] or 0)
        cg[k] = cg[k] or {}
        table.insert(cg[k], j)
      end
    end
    local gone, new = {}, {}   -- listings before not up whole now; listings now not up whole before
    for k, ps in pairs(pg) do
      local cs = cg[k] or {}
      table.sort(ps, function(x, y) return (pr[x + 2] or 0) < (pr[y + 2] or 0) end)
      table.sort(cs, function(x, y) return (cr[x + 2] or 0) < (cr[y + 2] or 0) end)
      local p = 1
      for _, j in ipairs(cs) do
        -- the one with the least time left that could still be this one
        while p <= #ps and (pr[ps[p] + 2] or 0) < (cr[j + 2] or 0) do gone[#gone + 1] = ps[p] p = p + 1 end
        if p <= #ps then
          local ei = Each(pr, ps[p])
          if not stayMin or ei < stayMin then stayMin = ei end   -- up the whole stretch at this price
          p = p + 1
        else new[#new + 1] = j end
      end
      for q = p, #ps do gone[#gone + 1] = ps[q] end
      cg[k] = nil
    end
    for _, cs in pairs(cg) do for _, j in ipairs(cs) do new[#new + 1] = j end end
    if #gone > 0 then
      -- 2. listed again
      local fresh, relisted, used = {}, {}, {}
      for _, j in ipairs(new) do
        if (cr[j + 2] or 0) >= veryLong and (cr[j + 1] or 0) > 0 then
          local k = Who(cr[j + 3]) .. "|" .. cr[j]
          fresh[k] = fresh[k] or {}
          table.insert(fresh[k], j)
        end
      end
      if next(fresh) then
        -- each fresh lot to a gone one of its size and seller
        local byN = {}
        for _, i in ipairs(gone) do
          local k = Who(pr[i + 3]) .. "|" .. pr[i]
          if fresh[k] then byN[k] = byN[k] or {} table.insert(byN[k], i) end
        end
        for k, f in pairs(fresh) do
          local g = byN[k]
          if g then
            table.sort(f, function(x, y) return Each(cr, x) < Each(cr, y) end)
            -- the gone one it replaced: priced at or above it, under twice it (an undercut, rarely by half); first one
            -- that can't have run out (one that could, has that to explain it), then the closest price
            for _, j in ipairs(f) do
              local e, best = Each(cr, j), nil
              for _, i in ipairs(g) do
                local ei = Each(pr, i)
                if not relisted[i] and ei >= e * (1 - 1e-9) and e * 2 >= ei then
                  local sure = (pr[i + 2] or 0) >= minTl
                  if not best or (sure and not best.sure) or (sure == best.sure and ei < best.each) then
                    best = { i = i, sure = sure, each = ei }
                  end
                end
              end
              if best then relisted[best.i], used[j] = 0, true end
            end
          end
        end
      end
      -- 3. a lot bought in part: what's up now at its seller and price each, with less in it and no more time left, is
      -- its rest, and the difference was bought, whatever its time left (running out takes a whole listing)
      local byKey, nowKey = {}, {}
      for _, i in ipairs(gone) do
        if not relisted[i] then
          local e = Who(pr[i + 3]) .. "|" .. EachKey(pr[i], pr[i + 1])
          byKey[e] = byKey[e] or {}
          table.insert(byKey[e], { n = pr[i], tl = pr[i + 2] or 0, each = Each(pr, i), who = Who(pr[i + 3]) })
        end
      end
      for _, j in ipairs(new) do
        if not used[j] and (cr[j + 1] or 0) > 0 then
          local e = Who(cr[j + 3]) .. "|" .. EachKey(cr[j], cr[j + 1])
          nowKey[e] = nowKey[e] or {}
          table.insert(nowKey[e], { n = cr[j], tl = cr[j + 2] or 0, each = Each(cr, j) })
        end
      end
      local bought, maxEach = 0, nil
      local extra = {}   -- with sellers named: units a seller has up now that aren't the rest of a lot of theirs
      local unsure = {}
      for e, lots in pairs(byKey) do
        local rests = nowKey[e] or {}
        table.sort(rests, function(x, y) if x.tl ~= y.tl then return x.tl > y.tl end return x.n > y.n end)
        table.sort(lots, function(x, y) if x.n ~= y.n then return x.n < y.n end return x.tl < y.tl end)
        for _, r in ipairs(rests) do
          for _, g in ipairs(lots) do
            if not g.rest and g.n > r.n and g.tl >= r.tl then g.rest, r.of = r.n, true break end
          end
        end
      end
      -- 3b. listed again cheaper, then bought from before the second scan: a lot gone with no rest at its price, and a
      -- fresh lot of the same seller at a lower price each with less in it: the difference was bought. (It may be
      -- someone else's new lot and the old one bought whole: then it's short by the new lot's size. Errs low.)
      local loose = {}
      for e, rests in pairs(nowKey) do
        for _, r in ipairs(rests) do
          if not r.of and r.tl >= veryLong then loose[#loose + 1] = { n = r.n, each = r.each, who = e:match("^(.-)|"), r = r } end
        end
      end
      if #loose > 0 then
        table.sort(loose, function(x, y) return x.each < y.each end)
        local left = {}
        for _, lots in pairs(byKey) do for _, g in ipairs(lots) do if not g.rest then left[#left + 1] = g end end end
        table.sort(left, function(x, y)
          if x.each ~= y.each then return x.each < y.each end
          if x.tl ~= y.tl then return x.tl > y.tl end
          return x.n < y.n
        end)
        for _, f in ipairs(loose) do
          local best
          for _, g in ipairs(left) do
            if not g.rest and g.who == f.who and g.n > f.n and f.each < g.each * (1 - 1e-6) and f.each * 2 >= g.each then
              local sure = g.tl >= minTl
              if not best or (sure and not best.sure) then best = { g = g, sure = sure } end
              if sure then break end
            end
          end
          if best then best.g.rest, best.g.restEach, f.r.of = f.n, f.each, true end
        end
      end
      for e, lots in pairs(byKey) do
        for _, g in ipairs(lots) do
          if g.rest then
            bought = bought + (g.n - g.rest)
            local at = g.restEach or g.each
            if not maxEach or at > maxEach then maxEach = at end
          elseif g.tl >= minTl then
            g.sure = true
          else
            unsure[#unsure + 1] = g
          end
        end
        if owners then
          for _, r in ipairs(nowKey[e] or {}) do
            if not r.of and lots[1] and lots[1].who ~= "" then extra[lots[1].who] = (extra[lots[1].who] or 0) + r.n end
          end
        end
      end
      if owners then
        for e, rests in pairs(nowKey) do
          if not byKey[e] then
            local who = e:match("^(.-)|")
            if who ~= "" then for _, r in ipairs(rests) do extra[who] = (extra[who] or 0) + r.n end end
          end
        end
      end
      -- 4. a whole listing gone that couldn't have run out was bought (less what its seller put up again elsewhere)
      for _, lots in pairs(byKey) do
        for _, g in ipairs(lots) do
          if g.sure then
            local n2 = g.n
            if g.who ~= "" and (extra[g.who] or 0) > 0 then
              local r2 = math.min(extra[g.who], n2)
              extra[g.who], n2 = extra[g.who] - r2, n2 - r2
            end
            if n2 > 0 then
              bought = bought + n2
              if not maxEach or g.each > maxEach then maxEach = g.each end
            end
          end
        end
      end
      -- 5. one that could have run out was bought when something dearer was: buyers take the cheapest first (the game
      -- sells a stackable from the cheapest listings up), so it went before the dearer one did. At the same price it
      -- can't be told from one that ran out, so it isn't counted (errs low)
      if maxEach and gapSec < LONG_GAP then
        local atTop = {}
        for _, g in ipairs(unsure) do
          if g.each < maxEach * (1 - 1e-6) then bought = bought + g.n
          elseif g.each <= maxEach * (1 + 1e-6) then atTop[#atTop + 1] = g end
        end
        -- at the dearest price bought at, the ones that could have run out were bought at the rate the ones that
        -- couldn't were, at that price
        if #atTop > 0 then
          local sureUnits, sureBought, shortUnits, shortBought = 0, 0, 0, 0
          for i = 1, #pr, 4 do
            if (pr[i + 1] or 0) > 0 and (pr[i] or 0) > 0 and math.abs(Each(pr, i) - maxEach) <= maxEach * 1e-6 then
              if (pr[i + 2] or 0) >= minTl then sureUnits = sureUnits + pr[i] else shortUnits = shortUnits + pr[i] end
            end
          end
          for _, lots in pairs(byKey) do
            for _, g in ipairs(lots) do
              if math.abs(g.each - maxEach) <= maxEach * 1e-6 then
                if g.rest and not g.restEach then
                  if g.tl >= minTl then sureBought = sureBought + (g.n - g.rest) else shortBought = shortBought + (g.n - g.rest) end
                elseif g.sure then sureBought = sureBought + g.n end
              end
            end
          end
          if sureUnits > 0 then
            local rate = math.min(1, sureBought / sureUnits)
            local goneShort = 0
            for _, g in ipairs(atTop) do goneShort = goneShort + g.n end
            bought = bought + math.max(0, math.min(goneShort, rate * shortUnits - shortBought))
          end
        end
      end
      -- 5b. over a long stretch (2 hours or more) one that could have run out may well have: it counts by how likely it
      -- is it was bought rather than ran out (finished below, once the whole market's been seen). This item's listings
      -- that couldn't run out: how much of each was bought (all of a whole one gone, part of one bought in part)
      if long then
        local frac = 0
        for _, lots in pairs(byKey) do
          for _, g in ipairs(lots) do
            if g.tl >= minTl then
              if g.rest then frac = frac + (g.n - g.rest) / g.n elseif g.sure then frac = frac + 1 end
            end
          end
        end
        mFrac = mFrac + frac
        for _, lots in pairs(byKey) do
          for _, g in ipairs(lots) do
            local at = g.rest and (g.restEach or g.each)
            if at and (not stayMin or at < stayMin) then stayMin = at end
          end
        end
        if #unsure > 0 then
          pending[id] = { bought = bought, unsure = unsure, frac = frac, lots = sureLots, maxEach = maxEach, stayMin = stayMin }
        end
      end
      if not pending[id] then
        local whole = math.floor(bought + 0.5)
        if whole > 0 then sold[id] = whole end
      end
    end
    n = n + 1
    if yield and n % 200 == 0 then yield() end
  end
  -- 5b, finished: the share of an item's sure listings bought (q), leaning on the whole market's share where the item
  -- has few (as if it had 2 more, sold at the market's rate); each that could have run out counts by the chance it was
  -- bought rather than ran out (BoughtIfGone).
  local qm = mLots > 0 and mFrac / mLots or 0
  for id, e in pairs(pending) do
    local q = (e.frac + 2 * qm) / (e.lots + 2)
    local bought = e.bought
    for _, g in ipairs(e.unsure) do
      local p
      if e.stayMin and g.each > e.stayMin * (1 + 1e-6) then
        p = 0   -- cheaper ones were up all along: buyers would have taken those first, so this one ran out
      else
        p = BoughtIfGone(g.tl, gapSec, veryLong, q)
        -- something dearer was bought: if this one was still up then, it went first (buyers take the cheapest)
        if e.maxEach and g.each < e.maxEach * (1 - 1e-6) then p = math.max(p, StillUp(g.tl, gapSec, veryLong)) end
      end
      bought = bought + g.n * p
    end
    local whole = math.floor(bought + 0.5)
    if whole > 0 then sold[id] = whole end
  end
  return sold
end
MW.SoldBetween = Sold

-- Two scans' listings of each item that changed between them, as text a guildmate can count sales from with their
-- own rule: "id|count:buyout:timeLeft[:seller];...|<the same, second scan>" a line. Items with the same listings in
-- both are left out. owners: keep sellers' names.
function MW.DiffText(prev, cur, owners, yield)
  local function List(r)
    if not r then return "" end
    local parts = {}
    for i = 1, #r, 4 do
      parts[#parts + 1] = r[i] .. ":" .. r[i + 1] .. ":" .. (r[i + 2] or 0) .. ((owners and (r[i + 3] or "") ~= "") and (":" .. r[i + 3]) or "")
    end
    table.sort(parts)
    return table.concat(parts, ";")
  end
  local lines, n = {}, 0
  local seen = {}
  for id, r in pairs(prev) do
    seen[id] = true
    local a, b = List(r), List(cur[id])
    if a ~= b then lines[#lines + 1] = id .. "|" .. a .. "|" .. b end
    n = n + 1
    if yield and n % 300 == 0 then yield() end
  end
  for id, r in pairs(cur) do
    if not seen[id] then lines[#lines + 1] = id .. "|" .. "|" .. List(r) end
  end
  return table.concat(lines, "\n")
end

-- Back from that text: two sets of rows as Sold takes them.
function MW.DiffRows(text)
  local prev, cur = {}, {}
  local function Into(t, id, list)
    for one in list:gmatch("[^;]+") do
      local c, b, tl, who = one:match("^(%d+):(%d+):(%d+):?(.*)$")
      if c then
        local r = t[id]
        if not r then r = {} t[id] = r end
        local k = #r
        r[k + 1], r[k + 2], r[k + 3], r[k + 4] = tonumber(c), tonumber(b), tonumber(tl), who or ""
      end
    end
  end
  for line in (text or ""):gmatch("[^\n]+") do
    local id, a, b = line:match("^(%d+)|([^|]*)|(.*)$")
    if id then
      id = tonumber(id)
      Into(prev, id, a)
      Into(cur, id, b)
      if not prev[id] then prev[id] = {} end
    end
  end
  return prev, cur
end

local function Overlaps(m, a, b)
  for _, sp in ipairs(m.spans) do
    if a < sp[2] and b > sp[1] then return true end
  end
  return false
end

-- How much of a to b no counted pair covers yet, as a share (0-1). Sales of a pair that partly overlaps what's counted
-- (yours and a guildmate's scans covering some of the same hours) count only for the hours that are new.
local function Uncovered(m, a, b)
  if b <= a then return 0 end
  local cuts = {}
  for _, sp in ipairs(m.spans) do
    local x, y = math.max(a, sp[1]), math.min(b, sp[2])
    if y > x then cuts[#cuts + 1] = { x, y } end
  end
  table.sort(cuts, function(p, q) return p[1] < q[1] end)
  local covered, reach = 0, a
  for _, c in ipairs(cuts) do
    if c[2] > reach then
      covered = covered + c[2] - math.max(c[1], reach)
      reach = c[2]
    end
  end
  return math.max(0, (b - a - covered) / (b - a))
end

local SHARE_DAYS = 7   -- pairs kept whole this long, to send to guildmates who missed them
-- How sales are counted, sent with each pair: 3 is Sold as it is now (Marketwright 0.7: lots bought in part, relists,
-- cheap listings with little time left). A guildmate's pair counted an older way is skipped.
local SALES_V = 3

local function SoldText(sold)
  local parts = {}
  for id, n in pairs(sold) do parts[#parts + 1] = id .. ":" .. n end
  return table.concat(parts, ",")
end

local function SoldFromText(text)
  local sold = {}
  for id, n in (text or ""):gmatch("(%d+):(%d+)") do sold[tonumber(id)] = tonumber(n) end
  return sold
end

-- Counts the sales between two scans, a and b seconds, into b's day: for the share of those hours not counted yet
-- (all of it, mostly). id: the pair's name, the same for every copy that hears of it (who scanned, when); by: who.
-- Returns false when it added nothing (those hours were counted already).
-- How busy each hour of your day is, from every item's sales in the scans (last `days`): a weight an hour, 1 for an
-- average hour, the day adding up to 24. Until enough of the day has been scanned (6 hours of it, 3 hours each), all
-- 1: sales a day are then sales an hour scanned times 24.
local hourCache
HourWeights = function(m, days)
  local today = DayOf(Now())
  local key = today .. ":" .. days .. ":" .. #m.spans
  if hourCache and hourCache.m == m and hourCache.key == key then return hourCache.w end
  local hh, hu = {}, {}
  for d = today - days + 1, today do
    local e = m.days[d]
    if e and e.hh then
      for h = 0, 23 do hh[h] = (hh[h] or 0) + (e.hh[h] or 0) hu[h] = (hu[h] or 0) + (e.hu and e.hu[h] or 0) end
    end
  end
  local rates, sum, n = {}, 0, 0
  for h = 0, 23 do
    if (hh[h] or 0) >= 3 then rates[h] = hu[h] / hh[h] sum = sum + rates[h] n = n + 1 end
  end
  local w = {}
  if n >= 6 and sum > 0 then
    local mean = sum / n
    local total = 0
    for h = 0, 23 do
      w[h] = rates[h] and math.max(0.25, math.min(4, rates[h] / mean)) or 1
      total = total + w[h]
    end
    for h = 0, 23 do w[h] = w[h] * 24 / total end
  else
    for h = 0, 23 do w[h] = 1 end
  end
  hourCache = { m = m, key = key, w = w }   -- m: each auction house has its own busy hours
  return w
end
MW.HourWeights = function(days) local m = Market() return m and HourWeights(m, days or 14) end

-- A day's scanned hours, weighed by how busy those hours are: an evening hour counts for more of the day's sales.
Weighed = function(e, w)
  if not e.hh then return e.h or 0 end
  local t = 0
  for h = 0, 23 do t = t + (e.hh[h] or 0) * w[h] end
  return t
end

local function AddSales(m, a, b, sold, source, id, by, v)
  local share = Uncovered(m, a, b)
  if share * (b - a) < 15 * 60 then
    Log("sales %s: those hours were counted already", source)
    if id then table.insert(m.spans, { a, b, id }) end
    return false
  end
  local hours = (b - a) / 3600 * share
  local d = DayOf(b)
  local e = m.days[d]
  if not e then e = { h = 0, s = {} } m.days[d] = e end
  e.h = e.h + hours
  local units, items = 0, 0
  for iid, n in pairs(sold) do
    e.s[iid] = (e.s[iid] or 0) + n * share
    units, items = units + n, items + 1
  end
  -- by the hour of your day: hours scanned, and how busy the market was (each item's sales, up to 20 an hour of the
  -- stretch, so one heavy seller doesn't speak for the market), for weighing what a day's sales are
  e.hh, e.hu = e.hh or {}, e.hu or {}
  local spanH = (b - a) / 3600
  local busy = 0
  for _, n in pairs(sold) do busy = busy + math.min(n, 20 * spanH) end
  local t = a
  while t < b do
    local hr = tonumber(date("%H", t))
    local nextT = math.min(b, t - (t % 3600) + 3600)
    local part = (nextT - t) / 3600
    e.hh[hr] = (e.hh[hr] or 0) + part * share
    e.hu[hr] = (e.hu[hr] or 0) + busy * part / spanH * share
    t = nextT
  end
  hourCache = nil
  table.insert(m.spans, { a, b, id })
  if id then
    m.pairs = m.pairs or {}
    local enc, data = Pack(SoldText(sold))
    m.pairs[id] = { a = a, b = b, by = by, enc = enc, data = data, v = v or SALES_V }
  end
  Log("sales %s: %.1f hours (%d%% new), %d units of %d items", source, hours, math.floor(share * 100 + 0.5), units, items)
  return true
end

local function HasPair(m, id)
  if not id then return false end
  for _, sp in ipairs(m.spans) do if sp[3] == id then return true end end
  return false
end

local function Prune(m)
  local today = DayOf(Now())
  for d in pairs(m.days) do
    if today - d >= KEEP_DAYS then m.days[d] = nil end
  end
  local keep = {}
  for _, sp in ipairs(m.spans) do if Now() - sp[2] < KEEP_DAYS * DAY then keep[#keep + 1] = sp end end
  m.spans = keep
  for id, pr in pairs(m.pairs or {}) do if Now() - pr.b > SHARE_DAYS * DAY then m.pairs[id] = nil end end
  for id, b in pairs(m.skipPairs or {}) do if Now() - b > SHARE_DAYS * DAY then m.skipPairs[id] = nil end end
  for id, se in pairs(m.searched or {}) do if Now() - se.t > SHARE_DAYS * DAY then m.searched[id] = nil end end
  -- the auction house list's prices: only until a scan is newer
  for id, br in pairs(m.browsed or {}) do if not m.scanAt or br.t < m.scanAt or Now() - br.t > DAY then m.browsed[id] = nil end end
  while #m.scans > 60 do table.remove(m.scans, 1) end
end

-- The latest prices from one scan's rows: "id,lowest,listed,value" a line, and how many items.
-- Each item's line: id, lowest each, how many listed, typical price, and (when the scan says who's selling) how many
-- others sell it within 5% of the lowest: who a sale of yours competes with.
local NEAR_LOW = 1.05
local function Snapshot(rows, yield)
  local lines, n = {}, 0
  for id, r in pairs(rows) do
    local units = {}
    local listed = 0
    for i = 1, #r, 4 do
      units[#units + 1] = { r[i + 1] / r[i], r[i] }
      listed = listed + r[i]
    end
    local typical = Typical(units)
    local low = units[1][1]
    local sellers, named = {}, false
    for i = 1, #r, 4 do
      local owner = r[i + 3]
      if type(owner) == "string" and owner ~= "" then
        named = true
        if r[i + 1] / r[i] <= low * NEAR_LOW and not MW.IsMe(owner) then sellers[owner] = true end
      end
    end
    local near = 0
    for _ in pairs(sellers) do near = near + 1 end
    n = n + 1
    lines[n] = id .. "," .. math.floor(low + 0.5) .. "," .. listed .. "," .. math.floor(typical + 0.5) .. (named and ("," .. near) or "")
    if yield and n % 300 == 0 then yield() end
  end
  return table.concat(lines, "\n"), n
end

---------------------------------------------------------------------------------------------------------------------
-- Work a little a frame

-- Returns step: calling it with rush set runs it on, without waiting for the next frame, while rush() says so.
local function Run(name, body, done)
  local co = coroutine.create(body)
  local function step(rush)
    if coroutine.status(co) == "dead" then return end
    local t0 = debugprofilestop and debugprofilestop() or 0
    repeat
      local ok, err = coroutine.resume(co, coroutine.yield)
      if not ok then
        Log("%s error: %s", name, tostring(err))
        if MW.Caught then MW.Caught(err, name) end   -- kept for /mw errors (Errors.lua)
        if done then done(false, err) end
        return
      end
    until coroutine.status(co) == "dead" or ((not rush or not rush()) and (not debugprofilestop or debugprofilestop() - t0 > BUDGET))
    if coroutine.status(co) == "dead" then
      if done then done(true) end
    elseif not rush then
      C_Timer.After(0, step)
    end
  end
  step()
  return step
end

-- For the other files (Sync.lua, AH.lua, Inventory.lua).
MW.I = {
  Now = Now, DayOf = DayOf, Log = Log, Say = Say, Market = Market, Pack = Pack, Unpack = Unpack, Run = Run,
  AddSales = AddSales, Overlaps = Overlaps, Uncovered = Uncovered, HasPair = HasPair, Prune = Prune, SoldText = SoldText,
  SoldFromText = SoldFromText, KEEP_DAYS = KEEP_DAYS, SHARE_DAYS = SHARE_DAYS, DAY = DAY,
  ResetItems = function() itemsCache = nil end, Items = Items, INTRA_KEEP = INTRA_KEEP, SALES_V = SALES_V,
  Sold = Sold, MAX_GAP = MAX_GAP, TakeDiff = function(id) local d = S.diff if d and d.id == id then return d end end,
  DB = function() return DB end,
}

---------------------------------------------------------------------------------------------------------------------
-- The full scan

-- Whether a scan can be asked for now, and the seconds until it can.
function MW.CanScan()
  if not (S.ahOpen and C_AuctionHouse and C_AuctionHouse.ReplicateItems) then return false, nil end
  local last = DB and DB.lastRequest or 0
  local hp = rawget(_G, "Hammerprice")
  if hp and hp.db and hp.db.lastFullScan then last = math.max(last, hp.db.lastFullScan) end
  local wait = last + COOLDOWN - Now()
  return wait <= 0, math.max(0, wait)
end

-- The full scan goes first. The owner, 6 Dec 2026: "i would prefer a scan to go through than sweeps". While one is
-- due (auto scan on, the game allows it) or asked for and its list not in yet, sweeps and background searches wait.
-- Only the first ask is waited on: once the server has left one unanswered (it happens: no list comes, sometimes after
-- "Internal auction error"), the next asks go between sweeps instead of holding everything for 90 s each. The owner,
-- 11 Dec 2026: "the last couple times i opened AH the MW scan just hung".
function MW.ScanFirst()
  if not (S.ahOpen and MW.On()) or S.reading or S.listWaiting then return false end
  if S.unanswered then return false end
  if S.asked and GetTime() - S.asked < MW.SCAN_ANSWER then return true end
  if not (DB and DB.autoScan) or (S.listAt and GetTime() - S.listAt < 120) then return false end
  return (MW.CanScan())
end

-- nothing else of ours with the server: a sweep page or a search still out could take the scan's turn
local function ScanClear()
  local A = MW.AH
  if not A then return true end
  local _, _, pageOut = A.Sweeping()
  local T = C_AuctionHouse
  local ready = not (T and T.IsThrottledMessageSystemReady) or T.IsThrottledMessageSystemReady()
  return ready and not A.Busy() and not pageOut
end

function MW.Scan(byHand)
  if not MW.On() then if byHand then Say("Marketwright is off. /mw on to turn it on.") end return end
  if S.reading then if byHand then Say("already reading a scan.") end return end
  local ok, wait = MW.CanScan()
  if not ok then
    if byHand then
      if not S.ahOpen then Say("open the auction house first.")
      else Say("the game allows the next full scan in " .. math.ceil((wait or 0) / 60) .. " min.") end
    end
    return
  end
  if not byHand and not ScanClear() then return end   -- asked again in a moment (MW.ScanBarUpdate)
  -- another add-on searching: an auto scan waits for it as for a search of yours (MW.AH.OtherQuiet)
  if not byHand and MW.AH and MW.AH.OtherQuiet and MW.AH.OtherQuiet() then return end
  S.askedBefore = DB.lastRequest or 0
  DB.lastRequest = Now()
  S.asked = GetTime()
  -- what else was going on, to learn why the server sometimes never answers
  local A = MW.AH
  local sweeping, _, pageOut = A and A.Sweeping and A.Sweeping()
  Log("asked for a full scan (server ready: %s, sweep: %s, search out: %s)",
    A and A.Ready and (A.Ready() and "yes" or "no") or "?",
    sweeping and (pageOut and "page out" or "between pages") or "no", A and A.Busy and (A.Busy() and "yes" or "no") or "?")
  if byHand then Say("scanning. Stay at the auction house until it's read.") end
  C_AuctionHouse.ReplicateItems()
end

-- The scan's list came: read it, then its prices and sales.
-- Reading the list takes a few seconds, a little each frame. Closing the auction house partway through reads the
-- rest at once (a moment's pause), while the client still has it: a scan isn't lost to closing too soon. When the
-- client has already let it go, the scan is dropped, and the last one stays the latest.
local function ReadScan()
  if S.reading then return end
  S.reading, S.listWaiting = true, false
  local started = GetTime()
  local at = Now()
  local m = Market()
  local result = {}
  S.rush = false
  S.readStep = Run("scan", function(yield)
    local n = C_AuctionHouse.GetNumReplicateItems() or 0
    Log("scan list: %d auctions", n)
    if n == 0 then
      if S.ahOpen then result.empty = true else result.closed = true end
      return
    end
    local rows, auctions, lines, minTl, maxTl, missing, named = {}, 0, {}, 9, 0, 0, false
    for i = 0, n - 1 do
      local _, _, count, _, _, _, _, _, _, buyout, _, _, _, owner, _, _, itemID = C_AuctionHouse.GetReplicateItemInfo(i)
      if not itemID then missing = missing + 1 end
      if itemID and (buyout or 0) > 0 and (count or 0) > 0 then
        local tl = C_AuctionHouse.GetReplicateItemTimeLeft and C_AuctionHouse.GetReplicateItemTimeLeft(i)
        if type(tl) == "number" then
          if tl < minTl then minTl = tl end
          if tl > maxTl then maxTl = tl end
        else
          tl = 0   -- not known: never counts as sure to be up
        end
        owner = owner or ""
        if owner ~= "" then named = true end
        local r = rows[itemID]
        if not r then r = {} rows[itemID] = r end
        local k = #r
        r[k + 1], r[k + 2], r[k + 3], r[k + 4] = count, buyout, tl, owner
        auctions = auctions + 1
        lines[auctions] = itemID .. "," .. count .. "," .. buyout .. ",0," .. tl .. "," .. owner
      end
      if i % 400 == 399 then
        S.readFrac = 0.8 * (i + 1) / n
        -- closed, and the client let the list go: what's left can't be read
        if not S.ahOpen and (C_AuctionHouse.GetNumReplicateItems() or 0) ~= n then result.closed = true return end
        yield()
      end
    end
    -- the last rows too: closed and let go while they were read
    if not S.ahOpen and (C_AuctionHouse.GetNumReplicateItems() or 0) ~= n then result.closed = true return end
    S.rush = false
    if missing > n * 0.1 then
      Log("scan list: %d of %d rows empty", missing, n)
      result.closed = not S.ahOpen
      result.empty = S.ahOpen
      return
    end
    -- time left is 1-4 on this client (4: more than 12 hours); a 0-3 client counts from 0
    local veryLong = (maxTl < 4 and minTl == 0) and 3 or 4
    S.readFrac = 0.85
    result.items, result.itemCount = Snapshot(rows, yield)
    S.readFrac = 0.92
    -- sales since the scan before
    local prev = m.prev
    if prev and prev.t and at - prev.t >= MIN_GAP and at - prev.t <= MAX_GAP then
      local csv = Unpack(prev.enc, prev.data)
      if csv then
        yield()
        local prows, powners = ParseRows(csv, yield)
        local sold = Sold(prows, rows, at - prev.t, prev.veryLong or veryLong, powners and named, yield)
        result.sold, result.from = sold, prev.t
        -- the listings that changed, for guildmates to count with their own rule
        result.diff = MW.DiffText(prows, rows, (powners and named) and true or false, yield)
        result.diffVeryLong = prev.veryLong or veryLong
      end
    elseif prev and prev.t then
      Log("scan before was %.1f hours earlier: no sales counted", (at - prev.t) / 3600)
    end
    yield()
    local enc, data = Pack("key,count,buyout,minBid,timeLeft,owner\n" .. table.concat(lines, "\n"))
    result.prev = { t = at, enc = enc, data = data, veryLong = veryLong, auctions = auctions }
    result.auctions = auctions
    result.rows = rows
  end, function(ok)
    S.reading, S.rush, S.readStep, S.readFrac = false, false, nil, nil
    if not ok then
      S.scanned = { t = GetTime(), text = "Marketwright: couldn't read the scan (/mw log)" }
      Say("couldn't read the scan. /mw log shows why.")
      return
    end
    if result.closed then
      S.scanned = { t = GetTime(), text = "Marketwright: closed before the scan was read" }
      Say("the auction house closed before the scan was read. Next time, stay a few seconds.")
      return
    end
    if result.empty then Log("empty scan list") S.scanned = { t = GetTime(), text = "Marketwright: the scan came back empty" } return end
    S.scanned = { t = GetTime(), ok = true, text = "Marketwright: scan read, " .. Commas(result.auctions) .. " auctions" }
    local before = m.items
    m.items, m.itemCount, m.scanAt, m.auctions = result.items, result.itemCount, at, result.auctions
    MW.NoteDaily(result.items, at)
    m.from = nil
    if MW.History then MW.History.NoteSnapshot(result.items, at) end
    m.prev = result.prev
    if MW.Record and MW.Record.Scanned then
      local okR, errR = pcall(MW.Record.Scanned, m)
      if not okR then Log("record: %s", tostring(errR)) end
    end
    if MW.Flips and MW.Flips.ScanVendor then pcall(MW.Flips.ScanVendor, m.items, at) end   -- vendor prices, read now
    -- resell: every stackable's listings, worked out in steps of their own (a slip there leaves the scan read)
    local rr = MW.Resell
    if rr and rr.ScanRows and rr.On and rr.On() then
      local rows, ids = result.rows, nil
      Run("resell", function(yield) ids = rr.ScanRows(rows, yield) end,
        function(okR) if okR and ids and rr.Scanned then rr.Scanned(ids) end end)
    end
    result.rows = nil
    local pairId
    if result.sold then
      pairId = MW.Me() .. "@" .. at
      AddSales(m, result.from, at, result.sold, "scan", pairId, MW.Me())
      local pr = m.pairs and m.pairs[pairId]
      if pr then pr.look = MW.PairLook(before, result.items, result.sold) end
      if result.diff then
        S.diff = { id = pairId, a = result.from, b = at, veryLong = result.diffVeryLong, text = result.diff }
      end
    end
    table.insert(m.scans, { t = at, n = result.auctions, items = result.itemCount, s = math.floor((GetTime() - started) * 10) / 10 })
    Prune(m)
    itemsCache = nil
    local _, _, _, hours, days = MW.Status()
    -- sales: from these scans only until the Forge has figures (MW.ForgeItems); then nothing is said of them
    Say(("read %s %s of %s %s.%s"):format(Commas(result.auctions), result.auctions == 1 and "auction" or "auctions",
      Commas(result.itemCount), result.itemCount == 1 and "item" or "items",
      MW.ForgeItems() and ""
      or hours > 0 and (" Sales from " .. math.floor(hours + 0.5) .. " hours of scans over " .. days .. (days == 1 and " day." or " days."))
      or " Sales start with your next scan, 15 minutes to 11 hours from now."))
    Changed()
    if MW.Sync then MW.Sync.Scanned(pairId) end
  end)
end
MW.ReadScan = ReadScan

---------------------------------------------------------------------------------------------------------------------
-- Hammerprice's saved scans aren't read: no price or sale comes from it. The owner, 7 Dec 2026, asked whether the
-- add-ons had broken from Hammerprice, and on hearing its scans and 14-day value still filled gaps: "Yes, remove it".
-- Market figures come from the Forge and from scans and searches of Marketwright's own.

---------------------------------------------------------------------------------------------------------------------
-- Item tooltips: lowest, typical, how many sell a day. In place of Hammerprice's (its own setting is left as it was:
-- it's switched off only while Marketwright runs, and back before the game saves).

-- The heading blue; each row's name gold, its value white, a side note grey (the owner, 10 Dec 2026: "add some colors
-- to the text to make it more readable"); sales a day green.
local LABEL, VALUE, MUTED = { 0.42, 0.78, 1 }, { 1, 1, 1 }, { 0.6, 0.6, 0.62 }
local NAME, SELLS = { 1, 0.82, 0.3 }, { 0.45, 0.85, 0.45 }

-- Rows another add-on adds under Marketwright's (Craftwright: what it costs to craft). fn(id) -> { { left, right,
-- tone } }, tone "good", "warn" or "dim". They show even for an item no scan has seen.
local tipRows = {}
function MW.OnTip(fn) if type(fn) == "function" then tipRows[#tipRows + 1] = fn end end
local TONE = { good = { 0.45, 0.85, 0.45 }, warn = { 1, 0.55, 0.15 }, dim = MUTED }
local function ExtraRows(id)
  local out = {}
  for _, fn in ipairs(tipRows) do
    local ok, rows = pcall(fn, id)
    if ok and type(rows) == "table" then
      for _, r in ipairs(rows) do if type(r) == "table" and r[1] and r[2] then out[#out + 1] = r end end
    end
  end
  return out
end

-- What a stack comes to at the price shown. The owner, 10 Dec 2026: "if you hold shift over a tool tip it will show
-- how much the stack is (so the prices * stack #)", then "just add stack of 3 if it is a stackable item, no need to do
-- the shift thing". The stack hovered in your bags, else a full stack; nothing for an item that doesn't stack. On
-- unless turned off (/mw stack).
function MW.TipStack(tt, id)
  if DB.tipStack == false then return nil end
  local n
  local owner = tt and tt.GetOwner and tt:GetOwner()
  if owner and owner.GetBagID and owner.GetID and C_Container and C_Container.GetContainerItemInfo then
    local ok, info = pcall(C_Container.GetContainerItemInfo, owner:GetBagID(), owner:GetID())
    if ok and type(info) == "table" and info.itemID == id then n = tonumber(info.stackCount) end
  end
  if not n then
    local get = C_Item and C_Item.GetItemInfo or GetItemInfo
    n = get and tonumber((select(8, get(id))))
  end
  if not n or n <= 1 then return nil end
  return n
end

-- Shift held over something crafted: what it's made from, how many of each and what they cost, and the materials'
-- total. The owner, 10 Dec 2026: "a shift function for MW would be to show if it is a crafted item, what it takes to
-- craft, how much it takes ... kind of like the market view that shows the components below". The recipe from
-- Craftwright's book (the cheapest of an item's recipes), prices as Craftwright buys them (a vendor's, else the
-- auction house's); nil without Craftwright or a recipe. { skill, makes, mats = { { id, n, each } }, total }
function MW.CraftOf(id)
  local CW = rawget(_G, "Craftwright")
  local K = type(CW) == "table" and CW.Book and CW.Book.Known
  if not (id and K and K.Makers and K.Recipe) then return nil end
  local price = function(mid)
    if CW.Profit and CW.Profit.BuyPrice then local ok, p = pcall(CW.Profit.BuyPrice, mid) if ok then return p end end
    local _, _, typical = MW.Item(mid)
    return typical
  end
  local best
  for _, sp in ipairs(K.Makers(id) or {}) do
    local r = K.Recipe(sp)
    if r and r.reagents and #r.reagents > 0 then
      local c = { skill = r.skill, makes = r.makes or 1, mats = {}, total = 0 }
      for i = 1, #r.reagents, 2 do
        local each = price(r.reagents[i])
        c.mats[#c.mats + 1] = { id = r.reagents[i], n = r.reagents[i + 1], each = each }
        if each and c.total then c.total = c.total + each * r.reagents[i + 1] else c.total = nil end
      end
      local per = c.total and c.total / c.makes
      if not best or (per and (not best.per or per < best.per)) then c.per = per best = c end
    end
  end
  return best
end

local function TooltipLines(tt, id)
  if not (DB and DB.tooltip and id and MW.On()) then return end
  local function row(left, right, c)
    c = c or VALUE
    tt:AddDoubleLine("  " .. left, right, NAME[1], NAME[2], NAME[3], c[1], c[2], c[3])
  end
  local extra = ExtraRows(id)
  -- Shift: what it's made from (MW.CraftOf), under everything else
  local craft = IsShiftKeyDown and IsShiftKeyDown() and MW.CraftOf(id)
  local function Craft()
    if not craft then return end
    row("Made from", (craft.skill or "a recipe") .. (craft.makes > 1 and (", makes " .. craft.makes) or ""), MUTED)
    for _, m in ipairs(craft.mats) do
      local name = (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(m.id)) or (GetItemInfo and GetItemInfo(m.id))
        or (MW.Flips and MW.Flips.ItemName and MW.Flips.ItemName(m.id)) or ("Item " .. m.id)
      row("  " .. m.n .. " " .. name, m.each and (MW.CoinMoney(m.each * m.n) .. (m.n > 1 and ("  " .. MW.Grey("(" .. MW.Money(m.each) .. " each)")) or ""))
        or "no price", m.each and VALUE or MUTED)
    end
    row("Materials", craft.total and (MW.CoinMoney(craft.total) .. (craft.makes > 1 and ("  " .. MW.Grey("(" .. MW.Money(craft.total / craft.makes) .. " each)")) or ""))
      or "not all priced", craft.total and VALUE or MUTED)
  end
  -- Alt: what disenchanting it gives and what that sells for (MW.Disenchant), under everything else
  local de
  if IsAltKeyDown and IsAltKeyDown() and MW.Disenchant then de = MW.Disenchant.Of(id) end
  local function Disenchant()
    if de == false then row("Disenchant", "not known", MUTED) return end
    if not de then return end
    row("Disenchant", de.total and ("Est: " .. MW.CoinMoney(de.total)) or "not all priced", de.total and VALUE or MUTED)
    for _, r in ipairs(de.rows) do
      local name = (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(r[1])) or (GetItemInfo and GetItemInfo(r[1]))
        or (MW.Flips and MW.Flips.ItemName and MW.Flips.ItemName(r[1])) or ("Item " .. r[1])
      row("  " .. (r[2] == r[3] and r[2] or (r[2] .. "-" .. r[3])) .. " " .. name,
        r[4] .. "%  " .. (r[5] and MW.Grey(MW.Money(r[5]) .. " each") or "no price"), r[5] and VALUE or MUTED)
    end
    if de.vendor then row("Vendor", MW.CoinMoney(de.vendor)) end
    local best, by = MW.Disenchant.Best(de)
    if best then row("Best", best .. (by > 0 and (", +" .. MW.Money(by)) or ""), TONE.good) end
  end
  local function Extra() for _, r in ipairs(extra) do row(r[1], r[2], TONE[r[3]] or VALUE) end Craft() Disenchant() end
  local function OnlyExtra()
    if #extra == 0 and not craft and de == nil then return end
    tt:AddLine(" ")
    tt:AddLine("Marketwright", LABEL[1], LABEL[2], LABEL[3])
    Extra()
  end
  local low, listed, typical, at = MW.Item(id)
  if not at then return OnlyExtra() end
  local perDay = MW.SoldPerDay(id)
  local seenAt
  if not low then
    local usual, t, _
    if MW.History then usual, _, t = MW.History.Get(id) end
    if usual then typical, seenAt = usual, t end
  end
  if not low and not typical and not perDay then return OnlyExtra() end
  tt:AddLine(" ")
  -- whose: a guildmate's scan when the price is from it; a search of yours (newer than the scan) is yours
  local m = Market()
  local from = m.from
  local searched = m.searched and m.searched[id]
  local browsed = m.browsed and m.browsed[id]
  local mine = (searched and searched.t == at and (not m.scanAt or searched.t > m.scanAt))
    or (browsed and browsed.t == at and (not m.scanAt or browsed.t > m.scanAt))
  local by = (not mine and from and not MW.IsMe(from)) and (" by " .. from:gsub("%-.*$", "")) or ""
  tt:AddDoubleLine("Marketwright", (mine and "searched " or "scanned ") .. Ago(at) .. by, LABEL[1], LABEL[2], LABEL[3], MUTED[1], MUTED[2], MUTED[3])
  -- one price: the typical one; the lowest too only when it's well under (more than a tenth)
  if low then
    local note = Commas(listed) .. " listed"
    if typical and low < typical * 0.9 then note = note .. ", lowest " .. MW.Money(low) end
    row("Price", MW.CoinMoney(typical or low) .. "  " .. MW.Grey("(" .. note .. ")"))
  else
    row("Price", "none listed" .. (typical and ("  (usually " .. MW.Money(typical)
      .. (seenAt and (", seen " .. Ago(seenAt)) or "") .. ")") or ""), MUTED)
  end
  local stack = (typical or low) and MW.TipStack(tt, id)
  if stack then row("Stack of " .. Commas(stack), MW.CoinMoney(math.floor((typical or low) * stack + 0.5))) end
  -- its floor bought out a moment ago, the price still up (MW.History.Reset)
  local out = MW.History and MW.History.Reset and MW.History.Reset(id)
  if out then row("Bought out", Ago(out.t) .. ": " .. Commas(out.gone) .. " at " .. MW.Money(out.from), TONE.warn) end
  -- under one a day: one decimal, or "under 0.1" (none only when none were seen)
  local function aDay(n)
    -- an estimate says so: the owner, 10 Dec 2026, "i do not like 'about' and such ... i'd rather see Est: 76 a day"
    if n >= 0.95 then return "Est: " .. Commas(math.floor(n + 0.5)) .. " a day" end
    if n >= 0.05 then return "Est: " .. (math.floor(n * 10 + 0.5) / 10) .. " a day" end
    return "under 0.1 a day"
  end
  -- sales: the Forge's once it has figures for this house (MW.SoldPerDay), one fact a line
  local forge = MW.ForgeItems()
  if forge then
    local sold, hrs = MW.ForgeSold(id)
    local function H(h)
      local s = h >= 10 and tostring(math.floor(h + 0.5)) or ("%.1f"):format(h):gsub("%.0$", "")
      return s .. (s == "1" and " hour" or " hours")
    end
    if sold then
      -- the hours watched aren't said: the owner, 10 Dec 2026, "no need to list watched there"
      row("Sells", sold > 0 and aDay(sold) or "none seen", sold >= 0.05 and SELLS or MUTED)
    elseif (hrs or 0) > 0 then
      -- under MW.FORGE_HRS: minutes scaled to a day are noise (20 gone in 6 min is not 4,800 a day)
      row("Sells", "watched " .. H(hrs) .. " so far", MUTED)
    end
    local old = MW.ForgeOld()
    if old then row("Forge", old, TONE.warn) end
    local b = forge[id]
    if type(b) == "table" then
      if (tonumber(b.reups) or 0) > 0 then row("Re-posted", b.reups .. (b.reups == 1 and " time" or " times")) end
      if (tonumber(b.takedowns) or 0) > 0 then row("Taken down", b.takedowns .. (b.takedowns == 1 and " time" or " times")) end
    end
  elseif perDay then
    row("Sells", perDay > 0 and aDay(perDay) or "none in your scans", perDay >= 0.05 and SELLS or MUTED)
  end
  Extra()
end

-- The item tooltip shown again, the way the game showed it: its own Set call (SetBagItem, SetHyperlink, ...) with the
-- same arguments, else its link. Never tt:RefreshData(): called from an add-on, the game's whole rebuild runs tainted
-- by Marketwright, and over a player or an NPC that meets secret values and errors (GameTooltip.lua:122
-- UnitPlayerControlled, SharedTooltipTemplates.lua:167 color, GetUnitAuraByAuraInstanceID; the owner's log, 12 Dec
-- 2026). The Set calls are secure delegates in the game's TooltipDataHandler.lua (CreateSecureDelegate): the rebuild
-- runs untainted, and the item post-call (TooltipLines) runs as on a hover. Anything but an item: nothing touched.
-- baseOnly: only the base Set calls (TooltipDataHandlerMixin), never the tooltip's own. ItemRefTooltip's own
-- SetHyperlink (ItemRefTooltipMixin, ItemRef.lua) closes it when handed the link it already shows, and is plain Lua,
-- so it would rebuild tainted. GameTooltip uses its own, so another add-on's hook on it still runs.
-- Returns "set", "link" or false (for the tests).
function MW.ReshowItem(tt, baseOnly)
  local info = tt.GetPrimaryTooltipInfo and tt:GetPrimaryTooltipInfo()
  local data = type(info) == "table" and info.tooltipData
  local item = Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item
  if type(data) ~= "table" or item == nil or data.type ~= item then return false end
  local base = rawget(_G, "TooltipDataHandlerMixin")
  local function Setter(name)
    local f
    if baseOnly then f = type(base) == "table" and base[name] else f = tt[name] end
    return type(f) == "function" and f or nil
  end
  local getter = info.getterName
  local set = type(getter) == "string" and getter:sub(1, 3) == "Get" and Setter((getter:gsub("^Get", "Set", 1)))
  if set then
    local a = type(info.getterArgs) == "table" and info.getterArgs or {}
    set(tt, (unpack or table.unpack)(a, 1, a.n or #a))
    return "set"
  end
  local link = type(data.hyperlink) == "string" and data.hyperlink
  if not link and tt.GetItem then local _, l = tt:GetItem() link = l end
  local sh = link and Setter("SetHyperlink")
  if sh then sh(tt, link) return "link" end
  return false
end

local function Reshow(tt, baseOnly)
  local ok, err = pcall(MW.ReshowItem, tt, baseOnly)
  if not ok and MW.Caught then MW.Caught(err, "the tooltip on Alt or Shift") end
end

-- Shift or Alt pressed or let go over an item: its tooltip again, with or without what it's made from (MW.CraftOf)
-- and what disenchanting it gives (MW.Disenchant). Held before the mouse gets there, the hover itself shows them.
-- An item link opened from chat (ItemRefTooltip) too, while the mouse is over it: Alt-clicking a link is the game's
-- modified click and never opens it (SetItemRef, ItemRef.lua), so Alt can only be pressed once it's open.
MW.OnShift = function(key)
  if not (key == "LSHIFT" or key == "RSHIFT" or key == "LALT" or key == "RALT") or not (DB and DB.tooltip and MW.On()) then return end
  local ref = rawget(_G, "ItemRefTooltip")
  if ref and ref.IsShown and ref:IsShown() and ref.GetPrimaryTooltipInfo and (not ref.IsMouseOver or ref:IsMouseOver()) then
    Reshow(ref, true)
  end
  local tt = GameTooltip
  if not (tt and tt.IsShown and tt:IsShown()) then return end
  if tt.GetPrimaryTooltipInfo then Reshow(tt) return end
  -- an engine without tooltip data: an item tooltip only, shown again by what it's over
  local _, link
  if tt.GetItem then _, link = tt:GetItem() end
  if not link then return end
  local owner = tt.GetOwner and tt:GetOwner()
  local enter = owner and owner.GetScript and owner:GetScript("OnEnter")
  if enter then pcall(enter, owner) end
end

-- Hammerprice's item tooltip off while Marketwright's is on, unless you keep both (/mw hp).
local function QuietHammerprice()
  local hp = rawget(_G, "Hammerprice")
  local s = hp and hp.db and hp.db.settings and hp.db.settings.tooltip
  if type(s) ~= "table" then return end
  if S.hpTip == nil then S.hpTip = s.enabled end
  if DB.tooltip and not DB.keepHammerprice and not DB.off then s.enabled = false else s.enabled = S.hpTip end
end

local function RestoreHammerprice()
  local hp = rawget(_G, "Hammerprice")
  local s = hp and hp.db and hp.db.settings and hp.db.settings.tooltip
  if type(s) == "table" and S.hpTip ~= nil then s.enabled = S.hpTip end
end

MW.QuietHammerprice = function() if DB then QuietHammerprice() end end

local function HookTooltips()
  if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tt, data)
      if tt ~= GameTooltip and tt ~= ItemRefTooltip then return end
      local id = data and data.id
      if not id and tt.GetItem then
        local _, link = tt:GetItem()
        id = link and tonumber(link:match("item:(%d+)"))
      end
      local ok, err = pcall(TooltipLines, tt, id)
      if not ok and MW.Caught then MW.Caught(err, "the item tooltip") end
    end)
  elseif GameTooltip and GameTooltip.HookScript then
    GameTooltip:HookScript("OnTooltipSetItem", function(tt)
      local _, link = tt:GetItem()
      local id = link and tonumber(link:match("item:(%d+)"))
      local ok, err = pcall(TooltipLines, tt, id)
      if not ok and MW.Caught then MW.Caught(err, "the item tooltip") end
    end)
  end
end

---------------------------------------------------------------------------------------------------------------------
-- Events

local ev = CreateFrame("Frame")
local handlers = {}
local function On(event, fn) handlers[event] = fn ev:RegisterEvent(event) end
ev:SetScript("OnEvent", function(_, event, ...)
  local fn = handlers[event]
  if fn then
    local ok, err = pcall(fn, ...)
    if not ok then Log("%s error: %s", event, tostring(err)) if MW.Caught then MW.Caught(err, event) end end
  end
end)

On("MODIFIER_STATE_CHANGED", function(key) MW.OnShift(key) end)

On("ADDON_LOADED", function(name)
  if name ~= "Marketwright" then return end
  MarketwrightDB = MarketwrightDB or {}
  DB = MarketwrightDB
  if DB.autoScan == nil or (not DB.autoScanChosen and DB.autoScan ~= AUTO_SCAN_DEFAULT) then DB.autoScan = AUTO_SCAN_DEFAULT end
  if DB.tooltip == nil then DB.tooltip = true end
  -- sales counted before 0.6 took a lot bought in part as all of it sold: those counts are dropped (the scans they
  -- came from aren't kept, so they can't be counted again); prices stay
  if (DB.salesV or 1) < SALES_V then
    local had = false
    for _, m in pairs(DB.markets or {}) do
      if next(m.days or {}) or next(m.pairs or {}) then had = true end
      m.days, m.spans, m.pairs, m.skipPairs = {}, {}, {}, nil
    end
    DB.imported = nil   -- Hammerprice's scans, where it still has them, are counted again the new way
    DB.salesV = SALES_V
    S.salesReset = had
  end
  -- 0.7.1 dropped stretches over 2 hours: the one it dropped here, put back (Restore.lua), counted the long-stretch way
  if DB.salesGap then
    local r = MW.RESTORE
    local m = r and DB.markets and DB.markets[r.market]
    if m and m.days and m.spans and not HasPair(m, r.id) and Now() - r.b < KEEP_DAYS * DAY then
      if AddSales(m, r.a, r.b, SoldFromText(r.sold), "put back", r.id, r.by, SALES_V) then S.restored = (r.b - r.a) / 3600 end
    end
    DB.salesGap = nil
  end
  -- a neutral auction house's scan that went in as your faction's, before 0.7.14: taken out (Repair.lua)
  if MW.RunRepairs then MW.RunRepairs() end

  DB.version = 1
  DB.log = MW.LogTrim(DB.log or {}, MW.LOG_KEEP)
  local get = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
  local okV, v = pcall(get or function() end, "Marketwright", "Version")
  Log("=== session: %s, Marketwright %s ===", MW.Me(), okV and tostring(v) or "?")
  -- known already: anything kept under the first name since (an older copy, Craftwright's carry-over) folded in
  if MW.FullName() then MW.Fold({ UnitName and UnitName("player") or "" }, MW.FullName()) end
  HookTooltips()
  if MW.Kit then MW.Kit.Load() end
end)

-- Your other characters kept under a first name: folded into the full name Hammerprice's record has for them (by
-- GUID), once. Each folds its own the next time you play it (MW.LearnFullName).
function MW.FoldAlts()
  if not DB or DB.altsFolded then return end
  local hp = rawget(_G, "Hammerprice")
  local ok, list = pcall(function() return hp.Inventory.Characters(true) end)
  if not (ok and type(list) == "table") then return end
  local myGUID = UnitGUID and UnitGUID("player")
  for _, ch in ipairs(list) do
    local full = StripRealm(ch.name)
    local first = full:match("^(%S+) ")
    if first and ch.guid ~= myGUID then MW.Fold({ first }, full) end
  end
  DB.altsFolded = Now()
end

On("GUILD_ROSTER_UPDATE", function() if not MW.FullName() then MW.FullNameFromRoster() end end)

On("PLAYER_LOGIN", function()
  -- the guild roster, for this character's full name
  if not MW.FullName() then
    if C_GuildInfo and C_GuildInfo.GuildRoster then pcall(C_GuildInfo.GuildRoster) elseif GuildRoster then pcall(GuildRoster) end
    MW.FullNameFromRoster()
  end
  pcall(MW.FoldAlts)
  if S.repaired then
    C_Timer.After(9, function()
      local r = S.repaired
      Say("Booty Bay's auction house is now kept apart from the Horde's.")
      Say(("Its Dec 5 scan is out of the Horde's data: %d prices, %.1f hours of sales."):format(r.prices, r.hours))
      if (DB and DB.markets and DB.markets[HomeKey()] and DB.markets[HomeKey()].scanAt) == nil then
        Say("Scan once at a Horde auction house for current prices.")
      end
    end)
  end
  if S.restored then
    C_Timer.After(8, function()
      Say(("the %d hours of sales dropped earlier are back, counted with the new rule for scans far apart."):format(math.floor(S.restored + 0.5)))
    end)
  end
  if S.salesReset then
    C_Timer.After(8, function()
      Say("sales counts were reset: before this version, a lot bought in part (91 of 6,000 shot) counted as all of it "
        .. "sold. They refill as you and the guild scan. Prices are kept.")
    end)
  end
  QuietHammerprice()
  C_Timer.After(2, QuietHammerprice)
end)

-- before the game saves: Hammerprice's tooltip setting as you left it
On("PLAYER_LOGOUT", RestoreHammerprice)

-- Neutral auction houses: the zones they're in have no other. By the zone's name, the town's, or the map.
MW.NEUTRAL = {
  zones = { ["Stranglethorn Vale"] = true, ["The Cape of Stranglethorn"] = true, ["Tanaris"] = true, ["Winterspring"] = true },
  towns = { ["Booty Bay"] = true, ["Gadgetzan"] = true, ["Everlook"] = true },
  maps = { [1434] = true, [1446] = true, [1452] = true },
  KEEP = 60 * DAY,   -- visits kept this long: anything else stamped in one isn't your faction's
}

-- Whether you're in a neutral auction house's zone, and what was seen (for the log).
function MW.AtNeutral()
  local N = MW.NEUTRAL
  local ok, yes, seen = pcall(function()
    local zone = GetRealZoneText and GetRealZoneText() or ""
    local town = GetSubZoneText and GetSubZoneText() or ""
    local map = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    local npc = UnitExists and UnitExists("npc") and UnitFactionGroup("npc") or nil
    local seen = ("map %s, %s / %s, auctioneer %s"):format(tostring(map), zone, town, tostring(npc))
    return (N.zones[zone] or N.towns[town] or (map and N.maps[map])) and true or false, seen
  end)
  if not ok then return false, "couldn't tell: " .. tostring(yes) end
  return yes, seen
end

-- Times in a visit to a neutral auction house (with a minute either side): what Hammerprice or an older guildmate's
-- copy noted then is the neutral house's, not your faction's.
function MW.NeutralVisit(t)
  if not (DB and t) then return false end
  local visits = DB.neutralVisits or {}
  for i, v in ipairs(visits) do
    local to = (S.neutral and i == #visits) and Now() or v[2] or v[1]
    if t >= v[1] - 60 and t <= to + 60 then return true end
  end
  return false
end

-- fn() when the auction house in use changes (a neutral one, or back to your faction's)
S.marketFns = {}
function MW.OnMarket(fn) S.marketFns[#S.marketFns + 1] = fn end
local function MarketMoved()
  itemsCache = nil
  for _, fn in ipairs(S.marketFns) do pcall(fn) end
  Changed()
end

local function Unpin()
  if not S.neutral then return end
  if S.reading then C_Timer.After(5, Unpin) return end
  local visits = DB and DB.neutralVisits
  if visits and visits[#visits] then visits[#visits][2] = Now() end
  S.neutral = nil
  Log("left the neutral auction house: your faction's prices again")
  MarketMoved()
end

On("ZONE_CHANGED_NEW_AREA", function() if S.neutral and not MW.AtNeutral() then Unpin() end end)
On("PLAYER_ENTERING_WORLD", function() if S.neutral and not MW.AtNeutral() then Unpin() end end)

-- The auction house window moves: drag it by its edge or title, and it opens where you left it (DB.ahPos). The owner,
-- 6 Dec 2026: "why cant i move the AH window i want to be able to do that". The game puts it back in its own place
-- each time it opens, and when another window makes it lay them out again, so it's put back where you left it then.
-- Everything beside it (the flip list, Craftwright's panels, the scan bar) is anchored to it and goes with it.
function MW.AHMove()
  local f = rawget(_G, "AuctionHouseFrame")
  if not f then return end
  if not f.mwMove then
    f.mwMove = true
    f:SetMovable(true)
    if f.SetClampedToScreen then f:SetClampedToScreen(true) end
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:HookScript("OnDragStart", function(self)
      if not MW.On() or (InCombatLockdown and InCombatLockdown()) then return end
      self.mwMoving = true
      self:StartMoving()
    end)
    f:HookScript("OnDragStop", function(self)
      if not self.mwMoving then return end
      self.mwMoving = nil
      self:StopMovingOrSizing()
      if self.SetUserPlaced then self:SetUserPlaced(false) end   -- ours to keep, not the game's layout file's
      local p, _, rp, x, y = self:GetPoint(1)
      if DB and p then DB.ahPos = { p, rp or p, x or 0, y or 0 } end
    end)
    f:HookScript("OnShow", function() MW.AHPlace() C_Timer.After(0, MW.AHPlace) end)
    if hooksecurefunc and rawget(_G, "UpdateUIPanelPositions") then
      hooksecurefunc("UpdateUIPanelPositions", function() if f:IsShown() then MW.AHPlace() end end)
    end
  end
  MW.AHPlace()
end

function MW.AHPlace()
  local f = rawget(_G, "AuctionHouseFrame")
  local p = DB and DB.ahPos
  if not (f and type(p) == "table" and p[1] and MW.On()) or f.mwMoving then return end
  if InCombatLockdown and InCombatLockdown() then return end
  f:ClearAllPoints()
  f:SetPoint(p[1], UIParent, p[2], p[3], p[4])
end

On("AUCTION_HOUSE_SHOW", function()
  S.ahOpen, S.ahOpenAt = true, GetTime()
  local neutral, seen = MW.AtNeutral()
  Log("auction house: %s (%s)", neutral and "neutral, kept apart" or "your faction's", seen)
  if neutral and DB then
    if not S.neutral then
      S.neutral = (GetRealmName and GetRealmName() or "") .. "-Neutral"
      DB.neutralVisits = DB.neutralVisits or {}
      table.insert(DB.neutralVisits, { Now(), Now() })
      local keep = {}
      for _, v in ipairs(DB.neutralVisits) do if Now() - (v[2] or v[1]) < MW.NEUTRAL.KEEP then keep[#keep + 1] = v end end
      DB.neutralVisits = keep
      MarketMoved()
    end
  elseif S.neutral then
    Unpin()
  end
  if not MW.On() then return end
  -- the game's window is made the first time the house opens, maybe after this: now, and again a moment later
  MW.AHMove()
  C_Timer.After(0, MW.AHMove)
  if MW.ScanBar then MW.ScanBar() end
  if DB and DB.autoScan then
    -- a moment first: another addon's scan (Hammerprice's) counts as ours too
    C_Timer.After(3, function()
      if S.ahOpen and MW.On() and not S.reading and not (S.listAt and GetTime() - S.listAt < 120) then MW.Scan(false) end
    end)
  end
end)

On("AUCTION_HOUSE_CLOSED", function()
  S.ahOpen = false
  local visits = S.neutral and DB and DB.neutralVisits
  if visits and visits[#visits] then visits[#visits][2] = Now() end
  if MW.ScanBarUpdate then C_Timer.After(0, MW.ScanBarUpdate) end
  -- a scan's list just came, or is being read: read it now, before the client lets it go
  if S.listWaiting then ReadScan() end
  if S.reading and S.readStep then
    S.rush = true
    local step = S.readStep
    step(function() return S.rush end)
    if S.reading and S.readStep then C_Timer.After(0, function() if S.readStep then S.readStep() end end) end
  end
end)

On("REPLICATE_ITEM_LIST_UPDATE", function()
  -- turned off: a full scan another add-on asked for is theirs, not read here (and no wait starts from it)
  if not MW.On() then return end
  -- the same list can be announced more than once
  if S.reading or (S.listAt and GetTime() - S.listAt < 60) then return end
  S.listAt, S.asked, S.unanswered = GetTime(), nil, nil
  S.listWaiting = true
  C_Timer.After(0.5, function() if S.listWaiting then ReadScan() end end)
end)

---------------------------------------------------------------------------------------------------------------------
-- The scan bar: over the auction house window, what the full scan is doing. Asked for and waiting on the server,
-- being read (how far), read (how many auctions, for a few seconds); otherwise when the next one can be asked for.

local bar
local function BarState()
  local now = GetTime()
  if S.reading then return ("Marketwright: reading the scan  %d%%"):format(math.floor((S.readFrac or 0) * 100)), S.readFrac or 0, "busy" end
  if S.listWaiting then return "Marketwright: the scan came, reading it", 0, "busy" end
  if S.asked and now - S.asked < MW.SCAN_ANSWER then return "Marketwright: full scan asked for, waiting on the server", nil, "wait" end
  if S.scanned and now - S.scanned.t < 12 then return S.scanned.text, 1, S.scanned.ok and "done" or "bad" end
  local ok, wait = MW.CanScan()
  if ok then
    if DB and DB.autoScan then return "Marketwright: full scan starting", nil, "wait" end
    return "Marketwright: a full scan can run now (/mw scan)", nil, "idle"
  end
  return ("Marketwright: next full scan in %d min"):format(math.max(1, math.ceil((wait or 0) / 60))), nil, "idle"
end
MW.ScanState = BarState

-- from the theme: busy and waiting the blue, done the green, an error the red, idle a muted fill
local function BarColors()
  local T = MW.Kit.T
  return { busy = T.blue, wait = T.blue, done = T.good, bad = T.bad, idle = T.panel2 }
end
function MW.ScanBar()
  if not bar then
    bar = CreateFrame("Frame", "MarketwrightScanBar", UIParent)
    bar:SetSize(340, 20)
    bar:SetFrameStrata("HIGH")
    local Kit = MW.Kit
    Kit.Fill(bar, "BACKGROUND", Kit.T.bg, 0.92)
    Kit.Border(bar, Kit.T.line)
    bar.fill = bar:CreateTexture(nil, "ARTWORK")
    bar.fill:SetPoint("TOPLEFT", 1, -1)
    bar.fill:SetPoint("BOTTOMLEFT", 1, 1)
    bar.text = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    bar.text:SetPoint("CENTER")
    bar.text:SetWidth(330)
    bar.text:SetWordWrap(false)
    bar.elapsed = 0
    bar:SetScript("OnUpdate", function(self, dt)
      self.elapsed = self.elapsed + (dt or 0)
      if self.elapsed < 0.1 then return end
      self.elapsed = 0
      MW.ScanBarUpdate()
    end)
  end
  bar:ClearAllPoints()
  local ah = rawget(_G, "AuctionHouseFrame")
  if ah then bar:SetPoint("BOTTOM", ah, "TOP", 0, 6) else bar:SetPoint("TOP", UIParent, "TOP", 0, -110) end
  bar:Show()
  MW.ScanBarUpdate()
end

function MW.ScanBarUpdate()
  if not bar then return end
  if not (S.ahOpen or S.reading) or not MW.On() then bar:Hide() return end
  -- asked, and no list came: the game didn't count it, so it may be asked for again
  if S.asked and GetTime() - S.asked >= MW.SCAN_ANSWER and not S.listWaiting and not S.reading then
    S.asked = nil
    S.unanswered = (S.unanswered or 0) + 1
    if S.unanswered <= MW.SCAN_RETRIES then
      if DB then DB.lastRequest = S.askedBefore or 0 end
      Log("full scan: no answer in %d s, asking again", MW.SCAN_ANSWER)
    else
      Log("full scan: no answer %d times, the next try in 15 minutes", S.unanswered)
      S.unanswered = nil
    end
  end
  -- the wait ran out while you're at the auction house (or the last ask got no answer): auto scan asks now, rather
  -- than only when the house opens
  if S.ahOpen and DB and DB.autoScan and GetTime() - (S.ahOpenAt or 0) > 3.5 and not S.reading and not S.listWaiting
     and not (S.asked and GetTime() - S.asked < MW.SCAN_ANSWER)
     and not (S.listAt and GetTime() - S.listAt < 120) and MW.CanScan() then
    MW.Scan(false)
  end
  local text, frac, kind = BarState()
  bar.text:SetText(text)
  local colors = BarColors()
  local c = colors[kind] or colors.idle
  MW.Kit.Paint(bar.fill, c, kind == "idle" and 0.9 or 0.75)
  local w = 338
  if kind == "wait" then
    -- waiting on the server: a fill that comes and goes
    frac = 0.15 + 0.15 * math.sin(GetTime() * 4)
  end
  bar.fill:SetWidth(math.max(1, w * math.min(1, frac or 1)))
end

---------------------------------------------------------------------------------------------------------------------
-- /mw

SLASH_MARKETWRIGHT1 = "/mw"
SLASH_MARKETWRIGHT2 = "/marketwright"
SlashCmdList.MARKETWRIGHT = function(msg)
  local raw = strtrim(msg or "")
  msg = string.lower(raw)
  if not DB then return end
  if msg == "scan" then MW.Scan(true)
  elseif msg:match("^price") or msg:match("^chart") then
    local what = strtrim(raw:sub(6))
    if what == "" then
      Say("/mw price <item link or name>: its last week and 3 days. Or right-click it in the auction house window, "
        .. "Ctrl+right-click it anywhere.")
    elseif MW.Charts then
      local id = MW.Charts.Find(what)
      if id then MW.Charts.Show(id) else Say("no item called \"" .. what .. "\" seen yet.") end
    end
  elseif (msg == "feedback" or msg:match("^feedback%s")) and MW.Record then
    local text = strtrim(raw:sub(9))
    if text == "" or text:lower() == "all" then
      for _, l in ipairs(MW.Record.NoteLines(text ~= "")) do Say(l) end
    else
      local how = MW.Record.Note(text)
      Say(how == "kept" and "kept." or how == "sent" and "thanks, sent."
        or "thanks. It's saved and sends itself the next time it can.")
    end
  elseif (msg == "errors" or msg:match("^errors%s")) and MW.Errors then
    MW.Errors.Slash(raw:sub(7))   -- errors the add-ons caught (Errors.lua)
  elseif msg == "sales" then
    if MW.Charts then MW.Charts.ShowMySales() end
  elseif msg == "market" then
    if MW.Index then MW.Index.Show() end   -- the market as indexes, and what's moving (Index.lua)
  elseif msg:match("^chat") then
    local tab = strtrim(msg:sub(5))
    if tab == "" then
      Say("chat lines go to " .. (MW.ChatFrame(DB.chatTab) and ("the " .. (DB.chatTab or "SI") .. " tab") or "the main chat tab")
        .. ". /mw chat <tab name> to change it.")
    else
      DB.chatTab = tab
      Say(MW.ChatFrame(tab) and ("chat lines go to the " .. tab .. " tab now.") or ("no chat tab called " .. tab .. ": the main one for now."))
    end
  elseif msg == "auto" or msg == "auto on" or msg == "auto off" then
    DB.autoScan = msg == "auto on" or (msg == "auto" and not DB.autoScan)
    DB.autoScanChosen = true
    Say("scan when the auction house opens: " .. (DB.autoScan and "on" or "off"))
  elseif msg == "tip" or msg == "tip on" or msg == "tip off" then
    DB.tooltip = msg == "tip on" or (msg == "tip" and not DB.tooltip)
    QuietHammerprice()
    Say("tooltip: " .. (DB.tooltip and "on, in place of Hammerprice's" or "off, Hammerprice's back"))
  elseif msg == "stack" then
    DB.tipStack = DB.tipStack == false
    Say("a stack's price in tooltips: " .. (DB.tipStack ~= false and "on" or "off"))
  elseif msg == "hp" then
    DB.keepHammerprice = not DB.keepHammerprice
    QuietHammerprice()
    Say("Hammerprice's tooltip too: " .. (DB.keepHammerprice and "yes" or "no"))
  elseif msg == "sync" then
    DB.sync = DB.sync == false
    Say("sharing with guildmates: " .. (DB.sync ~= false and "on" or "off"))
  elseif msg == "measure" then
    DB.measure = DB.measure == false
    Say("measuring sales at the auction house: " .. (DB.measure ~= false and "on" or "off"))
  elseif (msg == "watch" or msg:match("^watch%s")) and MW.Demand then
    -- the watch list: what's sold one at a time and searched every 20 minutes (Demand.lua), and pinning an item to it
    local D = MW.Demand
    local what = strtrim(raw:sub(6))
    -- its link when the game has it loaded (it can be clicked), else its name: the game's, or the one kept from
    -- when it was last seen (MW.Flips.ItemName)
    local function name(id)
      local info = C_Item and C_Item.GetItemInfo or rawget(_G, "GetItemInfo")
      local ok, n, link = pcall(info or function() end, id)
      if not ok then n, link = nil, nil end
      if link and link ~= "link" then return link end
      return n or (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(id))
        or (MW.Flips and MW.Flips.ItemName and MW.Flips.ItemName(id)) or ("Item " .. id)
    end
    if what ~= "" then
      local id = MW.Charts and MW.Charts.Find(what)
      if not id then Say("no item called \"" .. what .. "\" seen yet.")
      else
        local on = D.Pin(id)
        Say(on and ("watching " .. name(id) .. ". " .. (D.Single(id)
            and "It's searched every 20 minutes while the auction house is open."
            or "It stacks, so it's searched every 5 minutes with the rest."))
          or ("no longer pinned: " .. name(id) .. "."))
      end
    else
      local ids, pinned = D.Gear(), D.Pinned()
      if #ids == 0 then
        Say("nothing on the watch list yet. It fills at the auction house, from what's sold one at a time and listed "
          .. "from " .. MW.Money(D.GEAR_LEAST) .. " up. /mw watch <item link or name> pins one.")
      else
        Say("watching " .. #ids .. " sold one at a time, each searched every 20 minutes. "
          .. "/mw watch <item link or name> pins one, or lets it go.")
        for _, id in ipairs(ids) do
          local b, q = D.Listed(id)
          Say("  " .. name(id) .. (q > 0 and (": " .. MW.Money(b) .. ", " .. q .. " listed") or ": none listed")
            .. (pinned[id] and ", pinned" or ""))
        end
      end
    end
  elseif (msg == "flip" or msg:match("^flips?%s") or msg == "flips") and MW.Flips then
    MW.Flips.Slash(msg)   -- vendor flips (Flips.lua): the list in chat, or on, off
  elseif (msg == "resell" or msg:match("^resell%s")) and MW.Resell then
    MW.Resell.Slash(msg)  -- resell (Resell.lua): on, off
  elseif msg == "log" then
    for _, l in ipairs(LOG) do Out(l) end
  elseif msg == "debug" then DB.debug = not DB.debug Say("debug " .. (DB.debug and "on" or "off"))
  elseif msg == "on" or msg == "off" or msg == "toggle" then
    MW.SetOn(msg == "on" or (msg == "toggle" and not MW.On()))
  elseif msg == "minimap" then
    DB.minimapHide = not DB.minimapHide
    if MW.Settings and MW.Settings.Minimap then MW.Settings.Minimap() end
    Say("minimap button: " .. (DB.minimapHide and "hidden (/mw minimap brings it back)" or "shown"))
  elseif (msg == "settings" or msg == "options" or msg == "config") and MW.Settings then
    MW.Settings.Show()   -- every guild add-on opens its settings this way (guild-addons/CLAUDE.md)
  elseif msg == "" and MW.Settings then
    -- the settings window; the status lines are in it, and /mw status still prints them
    MW.Settings.Toggle()
  else
    for _, line in ipairs(MW.StatusLines()) do Say(line) end
  end
  if MW.Settings and MW.Settings.Sync then MW.Settings.Sync() end
end

-- What /mw status prints (and the settings window shows): the last scan, sharing, the commands.
function MW.StatusLines()
  local out = {}
  if not MW.On() then out[#out + 1] = "off: no scans, tooltips or sharing. /mw on to turn it on." end
  local at, auctions, items, hours, days = MW.Status()
  if not at then
    out[#out + 1] = DB.autoScan and "no scan yet. Open the auction house and it scans on its own (every 15 minutes)."
      or "no scan yet. Open the auction house and type /mw scan."
  else
    local from = Market().from and Market().from:gsub("%-.*$", "")
    out[#out + 1] = ("last scan %s%s: %s auctions, %s items.")
      :format(Ago(at), (from and not MW.IsMe(from)) and (" (" .. from .. "'s)") or " (yours)", Commas(auctions), Commas(items))
    -- sales come from these scans only until the Forge has figures
    if not MW.ForgeItems() then
      out[#out] = out[#out] .. (" Sales from %d hours of scans over %d %s (last 14 days).")
        :format(math.floor(hours + 0.5), days, days == 1 and "day" or "days")
    end
  end
  local peers = MW.Sync and MW.Sync.Peers() or {}
  if DB.sync == false then out[#out + 1] = "sharing with guildmates: off (/mw sync)"
  elseif #peers > 0 then out[#out + 1] = "sharing with " .. table.concat(peers, ", ") .. "."
  else out[#out + 1] = "sharing with guildmates: on, none with Marketwright heard from yet." end
  if MW.Flips and MW.Flips.DB() then
    out[#out + 1] = "vendor flips: " .. (MW.Flips.On() and ("on (" .. MW.Flips.FlipFloorText() .. ")") or "off") .. ". /mw flips"
  end
  out[#out + 1] = "/mw (this window)  ·  /mw status  ·  /mw price <item> (or right-click it at the AH, Ctrl+right-click anywhere)  ·  /mw sales  ·  /mw market  ·  /mw scan  ·  /mw chat <tab>  ·  /mw auto (scan when the AH opens: " .. (DB.autoScan and "on" or "off") .. ")  ·  /mw tip (tooltip: "
    .. (DB.tooltip and "on" or "off") .. ")  ·  /mw hp (Hammerprice's tooltip too: " .. (DB.keepHammerprice and "yes" or "no")
    .. ")  ·  /mw flips (on, off)  ·  /mw resell (on, off, ignored)  ·  /mw watch <item>  ·  /mw feedback <text>  ·  /mw errors  ·  /mw log  ·  /mw on, off  ·  /mw minimap"
  return out
end

-- Turns Marketwright on or off (MW.On, above) and says so.
function MW.SetOn(on)
  if not DB then return end
  DB.off = (not on) or nil
  QuietHammerprice()
  if not on and bar then bar:Hide() end
  if not on and MW.Flips and MW.Flips.Stop then pcall(MW.Flips.Stop) end
  if on and S.ahOpen and MW.ScanBar then MW.ScanBar() end
  Say(on and "on." or "off: no scans, tooltips or sharing until /mw on. Saved prices stay, and Craftwright still plans from them.")
  Changed()
end
