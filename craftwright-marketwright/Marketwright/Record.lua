-- The record kept for the Forge (docs/forge-link.md). Marketwright keeps only the latest of everything; the Forge, the
-- owner's always-on PC, keeps all of it. The owner, 5 Dec 2026: "i would certainly like to save as much info as we
-- can about these without being ridiculous for storage size".
--
--   The collector (the copy with the Forge's MarketwrightBrain add-on loaded) writes into MarketwrightDB.outbox:
--     each scan's prices, yours and guildmates' (s), your scans listing by listing (p), what changed between sweeps
--     of the auction house's list (w), and single searches with who sells them (q): its listings when they
--     changed, "=" when they didn't (once a minute at most), so the Forge knows the item was watched.
--     The Forge's answer says which it has (MarketwrightBrain.acked): those are dropped at login.
--   Everyone else holds their own last 10 scans (MarketwrightDB.held) and sends them to a collector over guild sync
--     when one is online, oldest first. Each is dropped once the collector says it has it ("As it shares with me it
--     purges from theirs").
--
--   Marketwright.Record.Collector()   true with the Forge's add-on loaded
--   Marketwright.Brain                the Forge's answer (nil without it)

local MW = Marketwright
local I = MW.I
local Record = {}
MW.Record = Record

Record.OUTBOX_MAX = 12 * 1024 * 1024   -- bytes of packed batches; past this the oldest go
Record.HELD_MAX = 10                   -- a guildmate's scans held for a collector: "enough to hold like 10 scans"
Record.ROWS_MAX = 60                   -- listings kept from one search, cheapest first
Record.Q_EVERY = 300                   -- seconds: searches go into the outbox as one batch this often
Record.Q_MAX = 400                     -- or once this many have changed
Record.SAME_EVERY = 60                 -- seconds: a search that found nothing changed is noted no more often
Record.ANNOUNCE = 600                  -- seconds between a collector's "I collect"
local K_COLLECT, K_HELD, K_GOT = "K", "X", "x"
local K_FORGE_ASK, K_FORGE = "f", "F"   -- "what I have of the Forge's figures", and the figures
-- Feedback (/mw feedback): a guildmate's note, and the collector's "got it". New kinds, so copies from before simply
-- don't hear them; nothing they send changed.
local K_NOTE, K_NOTE_GOT = "B", "b"
-- A guildmate's sweeps and searches, held for the collector like its scans (Y), and the collector's "got it" (y). The
-- owner, 7 Dec 2026, on hearing only the collector's own sweeps reached the Forge: "literally i thought we would make
-- their scans save to load to me", "like literally so high value". Copies from before don't send them or hear them.
local K_HELD_B, K_GOT_B = "Y", "y"
Record.HELD_B_MAX = 1024 * 1024   -- bytes of packed batches a guildmate holds; past this the oldest go
Record.NOTE_MAX = 400       -- characters of one note
Record.NOTES_HELD = 20      -- a guildmate's notes waiting for a collector
Record.NOTES_KEPT = 200     -- the collector's, newest kept (the Forge keeps the saved file whole)

local function DB() return I.DB and I.DB() end
local function Short(name) return (name or ""):gsub("%-.*$", "") end

function Record.Brain()
  local b = rawget(_G, "MarketwrightBrain")
  return type(b) == "table" and b or nil
end
function Record.Collector()
  local b = Record.Brain()
  return b and b.collector == true or false
end

---------------------------------------------------------------------------------------------------------------------
-- The outbox (the collector's)

local function Outbox()
  local d = DB()
  if not d then return nil end
  local o = d.outbox
  if type(o) ~= "table" or o.v ~= 1 or type(o.b) ~= "table" then
    o = { v = 1, id = I.Now(), seq = 0, bytes = 0, b = {} }
    d.outbox = o
  end
  return o
end
Record.Outbox = Outbox

-- A batch: a header line, then lines. Packed as Marketwright packs a scan.
local HoldBatch
function Record.Add(k, header, lines, by)
  local body = type(lines) == "table" and table.concat(lines, "\n") or (lines or "")
  if not Record.Collector() then
    -- anyone else: a sweep or searches held for the collector (Record.SendHeldB)
    if k == "w" or k == "q" then return HoldBatch(k, header, body) end
    return nil
  end
  local o = Outbox()
  if not o then return nil end
  local enc, data = I.Pack(header .. "\n" .. body)
  o.seq = o.seq + 1
  o.b[#o.b + 1] = { n = o.seq, k = k, t = I.Now(), by = by or MW.Me(), enc = enc, data = data }
  o.bytes = (o.bytes or 0) + #data
  Record.Trim()
  return o.seq
end

-- Past OUTBOX_MAX, the oldest go.
function Record.Trim()
  local o = Outbox()
  local dropped = 0
  while o.bytes > Record.OUTBOX_MAX and #o.b > 1 do
    local x = table.remove(o.b, 1)
    o.bytes, dropped = o.bytes - #x.data, dropped + 1
  end
  if dropped > 0 then I.Log("record: outbox full, %d oldest dropped (the Forge hasn't had them)", dropped) end
end

-- A batch packed already (a scan's listings, as Marketwright keeps them): its header in h, its text's first line the
-- columns' names.
function Record.AddPacked(k, header, enc, data)
  if not (Record.Collector() and data) then return nil end
  local o = Outbox()
  if not o then return nil end
  o.seq = o.seq + 1
  o.b[#o.b + 1] = { n = o.seq, k = k, t = I.Now(), by = MW.Me(), h = header, enc = enc, data = data }
  o.bytes = (o.bytes or 0) + #data
  Record.Trim()
  return o.seq
end

-- What the Forge has: dropped. Only for this outbox (a wiped saved file starts a new one).
function Record.Acked()
  local b, d = Record.Brain(), DB()
  local o = d and d.outbox
  local upTo = b and tonumber(b.acked)
  if not (upTo and o and type(o.b) == "table" and b.outbox == o.id) then return 0 end
  local keep, bytes, dropped = {}, 0, 0
  for _, x in ipairs(o.b) do
    if x.n <= upTo then dropped = dropped + 1 else keep[#keep + 1] = x bytes = bytes + #x.data end
  end
  o.b, o.bytes = keep, bytes
  if dropped > 0 then I.Log("record: the Forge has %d batches; dropped from the outbox", dropped) end
  return dropped
end

---------------------------------------------------------------------------------------------------------------------
-- Sweeps: what changed since the sweep before. The first after loading has every item it reached (there's nothing to
-- compare). A sweep that stopped part way (you searched, a page never came, you closed the house) still counts for
-- the items it reached: they're recorded, and nothing it didn't reach is called gone.
-- Each auction house has its own memory (a neutral one's listings are its own): before 11 Dec 2026 there was one for
-- the session, so a neutral house's first sweep was "what changed since your faction's", and a search there "=" when
-- it matched your faction's.

local cur   -- this sweep so far: .items { [id] = { b, q } }, .at, .pages, .key (its house), .t (its last page's time)
-- [market] = { base (every item's last figures from sweeps), wholeN (how many items the last whole sweep had),
--   shortN, shortRun (the last short sweep's size, and how many short ones running ended near it),
--   rows, line (searches: an item's last listings, and when its last line was written) }
local mem = {}
local function Mem(key)
  local m = mem[key]
  if not m then m = { shortRun = 0, rows = {}, line = {} } mem[key] = m end
  return m
end

-- A sweep with under this share of the items the last whole one had stopped part way: on 6 Dec one ended after 1 page
-- of 62 (a page that doesn't come in 10 s ends it).
Record.SWEEP_SHORT = 0.9
Record.SWEEP_V = 2

local function Count(t) local n = 0 for _ in pairs(t or {}) do n = n + 1 end return n end
Record.SWEEP_SHORT_RUN = 3        -- the third short sweep in a row at about the same size is the list's size now
Record.SWEEP_SHRINK_MIN = 0.5     -- but a list doesn't halve in a session: under this share is always part way

-- c: a sweep's items; whole: it went to the end of the list
local function Write(c, whole)
  if not c then return end
  local n = Count(c.items)
  if n == 0 then return end
  local key = c.key or MW.MarketKey()
  local m = Mem(key)
  local base, wholeN = m.base, m.wholeN
  if whole and wholeN and n < wholeN * Record.SWEEP_SHORT then
    -- short against the last whole sweep: stopped part way, unless the list itself shrank. Sweeps that keep ending at
    -- the same smaller size are the list's size now (before 6 Dec 2026 wholeN never came down, and no sweep was whole
    -- again that session, so nothing was ever called gone)
    local shortN = m.shortN
    m.shortRun = (shortN and math.abs(n - shortN) <= shortN * (1 - Record.SWEEP_SHORT)) and m.shortRun + 1 or 1
    m.shortN = n
    -- never from a sweep under half the list: one that stops on page 1 three times running isn't the list shrinking
    if m.shortRun < Record.SWEEP_SHORT_RUN or n < wholeN * Record.SWEEP_SHRINK_MIN then whole = false end
  end
  local first = base == nil
  local kind = (first and whole) and "full" or (whole and "changes" or "part")
  local lines = {}
  for id, e in pairs(c.items) do
    local was = base and base[id]
    if first or not was or was[1] ~= e[1] or was[2] ~= e[2] then lines[#lines + 1] = id .. "," .. e[1] .. "," .. e[2] end
  end
  base = base or {}
  m.base = base
  if whole then
    -- only a sweep to the end of the list can say what's gone
    if not first then
      for id in pairs(base) do if not c.items[id] then lines[#lines + 1] = id .. ",0,0" base[id] = nil end end
    end
    m.wholeN, m.shortN, m.shortRun = n, nil, 0
  else
    I.Log("record: a sweep stopped part way (%d items%s): kept what it reached", n, wholeN and (" of about " .. wholeN) or "")
  end
  for id, e in pairs(c.items) do base[id] = e end
  table.sort(lines)
  local A, pages = MW.AH, nil
  if A and A.LastSweep then pages = select(4, A.LastSweep()) end   -- not through "and": that keeps only the first
  if not whole then pages = c.pages or pages end
  -- the last field: the sweep version (2, since 0.7.22: every item in the list). The Forge leaves out sweeps without it.
  -- its time: when its last page was read. One cut short is written later (the next sweep's first page, the house
  -- closing: 25 minutes on in one case), and the Forge files every row at this time.
  Record.Add("w", table.concat({ key, c.t or I.Now(), kind, pages or 0, Record.SWEEP_V }, "\t"), lines)
end

-- a sweep that never reached its end: what it has so far
function Record.SweepCut()
  local c = cur
  cur = nil
  Write(c, false)
end

function Record.Looked(ids, kind)
  if kind ~= "browse" then return end
  local A = MW.AH
  local at, pages
  if A and A.Sweeping then at, pages = A.Sweeping() end
  if not at then return end   -- your own browsing: not the whole list
  local key = MW.MarketKey()
  if cur and (cur.at ~= at or cur.key ~= key) then Record.SweepCut() end   -- the one before never finished
  if not cur then cur = { at = at, key = key, items = {} } end
  cur.pages = pages or cur.pages
  cur.t = I.Now()
  -- a page at a time; an item met again (another page, or the whole list so far) takes the newer figures
  for id, e in pairs(ids or {}) do cur.items[id] = { e.b, e.q } end
end

-- whole false: it ended without reaching the end of the list (a page never came)
function Record.Swept(_, _, whole)
  local c = cur
  cur = nil
  Write(c, whole ~= false)
end

---------------------------------------------------------------------------------------------------------------------
-- Searches: an item's listings, with who sells them, when they've changed since its last search.

local qlines, qfirst, qlast, qkey = {}, nil, nil, nil   -- qkey: the house the lines waiting are from

local function RowsText(ls)
  local out = {}
  for i = 1, math.min(#ls, Record.ROWS_MAX) do
    local l = ls[i]
    out[i] = (l.price or 0) .. ":" .. (l.qty or 0) .. ":" .. (l.owners or "") .. ":" .. (l.left or "")
  end
  return table.concat(out, ";")
end

function Record.FlushSearches()
  if #qlines == 0 then return end
  local lines = qlines
  qlines = {}
  Record.Add("q", table.concat({ qkey or MW.MarketKey(), qfirst or I.Now(), qlast or I.Now() }, "\t"), lines)
  qfirst, qlast, qkey = nil, nil, nil
end

function Record.Searched(kind, id, ls, full)
  if not (full and id) then return end
  local text = RowsText(ls or {})
  local now = I.Now()
  local key = MW.MarketKey()
  if qkey and qkey ~= key then Record.FlushSearches() end   -- another house's, still waiting: out under its name
  local m = Mem(key)
  local lastRows, lastLine = m.rows, m.line
  if lastRows[id] == text then
    -- nothing changed: "=", so the Forge counts the time as watched with nothing sold. Only the collector's: the
    -- Forge reads "=" as the same as that item's last search from anyone, and a guildmate's last isn't always that
    if not Record.Collector() then return end
    if now - (lastLine[id] or 0) < Record.SAME_EVERY then return end
    text = "="
  else
    lastRows[id] = text
  end
  lastLine[id] = now
  qlines[#qlines + 1] = now .. "," .. id .. "," .. (kind == "commodity" and "c" or "i") .. "," .. text
  qfirst, qlast, qkey = qfirst or now, now, key
  if #qlines >= Record.Q_MAX or now - qfirst >= Record.Q_EVERY then Record.FlushSearches() end
end

---------------------------------------------------------------------------------------------------------------------
-- Scans

local function SnapshotText(m, by)
  return table.concat({ MW.MarketKey(), m.scanAt, m.auctions or 0, m.itemCount or 0, by or m.from or MW.Me() }, "\t") .. "\n" .. m.items
end

local recorded = {}   -- [by .. "@" .. scan time]: in the outbox this session

local function RecordScan(by, scanAt, text)
  local key = Short(by) .. "@" .. scanAt
  if recorded[key] then return end
  recorded[key] = true
  local head, rest = text:match("^([^\n]*)\n?(.*)$")
  Record.Add("s", head or "", rest or "", by)
end

local function HoldScan(t, text, by)
  local d = DB()
  if not d then return end
  d.held = type(d.held) == "table" and d.held or {}
  for _, h in ipairs(d.held) do if h.t == t then return end end
  local enc, data = I.Pack(text)
  d.held[#d.held + 1] = { t = t, enc = enc, data = data, by = by }
  while #d.held > Record.HELD_MAX do table.remove(d.held, 1) end
end

-- One of ours was read (m: the market it went into).
function Record.Scanned(m)
  if not (m and m.items and m.scanAt) then return end
  local text = SnapshotText(m, MW.Me())
  if Record.Collector() then
    RecordScan(MW.Me(), m.scanAt, text)
    -- its listings as they were kept, packed already (not packed again: 6 MB would stall the game), the header beside
    local p = m.prev
    if p and p.t == m.scanAt and p.data then
      Record.AddPacked("p", table.concat({ MW.MarketKey(), p.t, p.veryLong or 4 }, "\t"), p.enc, p.data)
    end
  else
    HoldScan(m.scanAt, text, MW.Me())
    Record.SendHeld()
  end
end

---------------------------------------------------------------------------------------------------------------------
-- Guild sync: K "I collect", X a held scan, x "got it"

local collector, collectorAt, sending   -- who collects (heard lately), when, the held scan on its way (its time)

local function Ack(by, t)
  local S = MW.Sync
  if not (S and S.Send) then return end
  S.Send(K_GOT, Short(by) .. "@" .. t, function() return by .. "\t" .. t end)
end

-- A guildmate's scan reached us, live (S) or held (X): into the outbox, and say we have it.
function Record.GotScan(by, scanAt, text)
  if not (Record.Collector() and by and scanAt and text) then return end
  RecordScan(by, scanAt, text)
  Ack(by, scanAt)
end

function Record.SendHeld()
  local S, d = MW.Sync, DB()
  if not (S and S.SendLater and d and type(d.held) == "table" and d.held[1]) then return end
  if Record.Collector() or not collector or not collectorAt or GetTime() - collectorAt > Record.ANNOUNCE * 2 then return end
  local h = d.held[1]
  if sending == h.t then return end
  local text = I.Unpack(h.enc, h.data)
  if not text then table.remove(d.held, 1) return Record.SendHeld() end
  sending = h.t
  S.SendLater(K_HELD, tostring(h.t), function() return text end)
  I.Log("record: sending a held scan (%d of %d) to %s", 1, #d.held, Short(collector))
end

-- A guildmate's sweep or searches: held, packed, until the collector says it has them. "k\tn\nheader\nlines".
local sendingB   -- the held batch on its way (its number)
HoldBatch = function(k, header, body)
  local d = DB()
  if not d then return nil end
  local hb = type(d.heldB) == "table" and type(d.heldB.b) == "table" and d.heldB or { seq = 0, b = {}, bytes = 0 }
  d.heldB = hb
  hb.seq = (hb.seq or 0) + 1
  local enc, data = I.Pack(k .. "\t" .. hb.seq .. "\n" .. header .. "\n" .. body)
  hb.b[#hb.b + 1] = { n = hb.seq, by = MW.Me(), enc = enc, data = data }
  hb.bytes = (hb.bytes or 0) + #data
  while hb.bytes > Record.HELD_B_MAX and #hb.b > 1 do
    local x = table.remove(hb.b, 1)
    hb.bytes = hb.bytes - #x.data
  end
  Record.SendHeldB()
  return hb.seq
end

function Record.SendHeldB()
  local S, d = MW.Sync, DB()
  local hb = d and type(d.heldB) == "table" and d.heldB
  if not (S and S.SendLater and hb and type(hb.b) == "table" and hb.b[1]) then return end
  if Record.Collector() or not collector or not collectorAt or GetTime() - collectorAt > Record.ANNOUNCE * 2 then return end
  local h = hb.b[1]
  if sendingB == h.n then return end
  local text = I.Unpack(h.enc, h.data)
  if not text then
    table.remove(hb.b, 1)
    hb.bytes = (hb.bytes or 0) - #(h.data or "")
    return Record.SendHeldB()
  end
  sendingB = h.n
  local by = h.by or MW.Me()
  S.SendLater(K_HELD_B, Short(by) .. "@" .. h.n, function() return by .. "\t" .. text end)
end

-- The collector: a guildmate's sweep or searches into the outbox, under their name, and "got it".
-- Kept once: the same one comes again when our "got it" was lost (they send from the oldest again each time they hear
-- "I collect"). "Got it" is said every time, or they'd never drop it. Known by its header and size as well as its
-- number: their numbers start over when their saved file is wiped, and each PC of theirs has its own.
-- The outbox is saved and the session's memory isn't, so each one taken is marked in the outbox too (`from`): one
-- that comes again after a /reload is known while the first is still waiting there for the Forge.
local heldSeen = {}   -- [by .. "@" .. number] = its header and size: in the outbox this session
local function GotHeldB(sender, text)
  if not Record.Collector() then return end
  local by, k, n, header, body = text:match("^([^\t]+)\t(%a)\t(%d+)\n([^\n]*)\n?(.*)$")
  if not (by and (k == "w" or k == "q")) then return end
  local key, what = Short(by) .. "@" .. n, k .. "\t" .. header .. "\t" .. #body
  local mark = (key .. " " .. what):gsub("%c", " ")
  local have = heldSeen[key] == what
  if not have then
    local o = Outbox()
    for _, x in ipairs(o and o.b or {}) do
      if x.from == mark then have = true break end
    end
  end
  heldSeen[key] = what
  if not have then
    local seq = Record.Add(k, header, body, by)
    local o = Outbox()
    local x = seq and o and o.b[#o.b]
    if x and x.n == seq then x.from = mark end
  end
  local S = MW.Sync
  if S and S.Send then S.Send(K_GOT_B, Short(by) .. "@" .. n, function() return by .. "\t" .. n end) end
end

local function GotAckB(_, text)
  local name, n = text:match("^([^\t]+)\t(%d+)$")
  n = tonumber(n)
  local d = DB()
  local hb = d and type(d.heldB) == "table" and d.heldB
  if not (name and n and hb and type(hb.b) == "table") then return end
  for i, h in ipairs(hb.b) do
    local by = h.by or MW.Me()
    if h.n == n and (name == by or name == Short(by)) then
      table.remove(hb.b, i)
      hb.bytes = (hb.bytes or 0) - #(h.data or "")
      if sendingB == n then sendingB = nil end
      Record.SendHeldB()
      return
    end
  end
end

---------------------------------------------------------------------------------------------------------------------
-- The Forge's figures, out to the guild: f "mine are from <time>", F the figures, when the collector's are newer.
-- A guildmate keeps them in MarketwrightDB.forge[market] = { at, items }, which MW.ForgeItems reads.

-- the time of the Forge's figures this copy has for its market (0 for none)
function Record.ForgeAt()
  local d = DB()
  local f = d and type(d.forge) == "table" and d.forge[MW.MarketKey()]
  return type(f) == "table" and tonumber(f.at) or 0
end

function Record.AskForge()
  local S = MW.Sync
  if Record.Collector() or not (S and S.Send) then return end
  local key, at = MW.MarketKey(), Record.ForgeAt()
  S.Send(K_FORGE_ASK, "f", function() return key .. "\t" .. at end)
end

-- the collector's figures as text: "market\tat" and then "id,sold,hrs[,est[,usual,udays]]" for each item watched
-- long enough. The usual price (from every copy's scans, the same for everyone: History.Get) goes after est, est then
-- written as 0 when there's none, so a copy from before it reads the line as it always did and leaves the rest.
-- Then "p<id>,<paid>" for each that has the highest price that really sold lately (MW.ForgePaid): a line of its own,
-- which a copy from before it doesn't read (its lines start with a number), so it isn't put on the item's line,
-- where the usual price's match would stop matching.
function Record.ForgeText()
  local br = MW.Brain
  local key = MW.MarketKey()
  local items = br and type(br.markets) == "table" and br.markets[key]
  if not (tonumber(br and br.at) and type(items) == "table") then return nil end
  local out = { key .. "\t" .. math.floor(br.at) }
  local ids = {}
  for id, e in pairs(items) do
    if type(e) == "table" and tonumber(e.sold) and (tonumber(e.hrs) or 0) >= MW.FORGE_HRS then ids[#ids + 1] = id end
  end
  table.sort(ids)
  for _, id in ipairs(ids) do
    local e = items[id]
    local l = ("%d,%s,%d"):format(id, ("%.1f"):format(tonumber(e.sold)):gsub("%.0$", ""), math.floor(tonumber(e.hrs) + 0.5))
    local est = tonumber(e.est) or 0
    local usual, udays = tonumber(e.usual), tonumber(e.udays)
    local hasUsual = usual and udays and usual > 0 and udays > 0
    if est > 0 or hasUsual then l = l .. "," .. ("%.1f"):format(est):gsub("%.0$", "") end
    if hasUsual then l = l .. "," .. math.floor(usual + 0.5) .. "," .. math.floor(udays) end
    out[#out + 1] = l
  end
  for _, id in ipairs(ids) do
    local p = tonumber(items[id].paid)
    if p and p > 0 then out[#out + 1] = ("p%d,%d"):format(id, math.floor(p + 0.5)) end
  end
  if #ids == 0 then return nil end
  return table.concat(out, "\n")
end

local function GotForgeAsk(sender, text)
  local S = MW.Sync
  if not (Record.Collector() and S and S.SendLater) then return end
  local key, at = text:match("^([^\t]*)\t(%d+)$")
  if key ~= MW.MarketKey() then return end
  local br = MW.Brain
  local mine = br and tonumber(br.at)
  if not mine or mine <= tonumber(at) then return end
  local t = Record.ForgeText()
  if not t then return end
  -- one on its way per brain: everyone in the guild hears it, so a second asker needs nothing more. Ahead of the
  -- prices and sales counts waiting to go (Sync.SendSoon): behind 40 minutes of those, 8 Dec 2026, a guildmate who
  -- logged off first never got them. The second line in /mw log is the one that says they went.
  (S.SendSoon or S.SendLater)(K_FORGE, key .. "@" .. math.floor(mine), function() return t end, function()
    I.Log("record: the Forge's figures are out to the guild, all of them")
  end)
  I.Log("record: the Forge's figures sent to the guild (%s asked)", Short(sender))
end

local function GotForge(sender, text)
  if Record.Collector() then return end
  local head = text:match("^([^\n]*)") or ""
  local key, at = head:match("^([^\t]*)\t(%d+)$")
  at = tonumber(at)
  if key ~= MW.MarketKey() or not at or at <= Record.ForgeAt() then return end
  local items, n = {}, 0
  for id, sold, hrs, est, rest in text:gmatch("\n(%d+),([%d%.]+),(%d+),?([%d%.]*)([^\n]*)") do
    local e = { sold = tonumber(sold), hrs = tonumber(hrs), est = tonumber(est) }
    local usual, udays = rest:match("^,(%d+),(%d+)$")
    if usual then e.usual, e.udays = tonumber(usual), tonumber(udays) end
    items[tonumber(id)] = e
    n = n + 1
  end
  for id, p in text:gmatch("\np(%d+),(%d+)") do
    local e = items[tonumber(id)]
    if e then e.paid = tonumber(p) end
  end
  if n == 0 then return end
  local d = DB()
  if not d then return end
  if type(d.forge) ~= "table" then d.forge = {} end
  d.forge[key] = { at = at, items = items, from = sender }
  I.Log("record: the Forge's figures for %d items, from %s", n, Short(sender))
end

local function GotCollect(sender, text)
  if text ~= MW.MarketKey() then return end
  collector, collectorAt = sender, GetTime()
  sending, sendingB = nil, nil   -- whatever was on its way may not have reached them: from the oldest again
  Record.SendHeld()
  Record.SendHeldB()
  Record.AskForge()
  Record.SendNotes()
  if MW.Errors then pcall(MW.Errors.Send, true) end   -- errors the add-ons caught (Errors.lua), the same way
end

local function GotHeld(sender, text)
  local head = text:match("^([^\n]*)") or ""
  local f = {}
  for v in head:gmatch("[^\t]+") do f[#f + 1] = v end
  local scanAt = tonumber(f[2])
  if not scanAt then return end
  Record.GotScan(f[5] or sender, scanAt, text)
end

local function GotAck(_, text)
  local name, t = text:match("^([^\t]+)\t(%d+)$")
  t = tonumber(t)
  local d = DB()
  if not (name and t and d and type(d.held) == "table") then return end
  -- held is the account's: a scan held on your bank alt is acknowledged to the alt's name while you play your main
  -- (before 6 Dec 2026 only the character played now was matched, and the alt's scan went again every 10 minutes)
  local function Scanner(h)
    if h.by then return h.by end
    local text = I.Unpack(h.enc, h.data)
    local head = text and text:match("^[^\n]*")
    local f = {}
    for v in (head or ""):gmatch("[^\t]+") do f[#f + 1] = v end
    return f[5]
  end
  local function Ours(by) return by and (name == by or name == Short(by)) end
  local ours = Ours(MW.Me())
  for i, h in ipairs(d.held) do
    if h.t == t and (ours or Ours(Scanner(h))) then
      ours = true
      table.remove(d.held, i)
      I.Log("record: the collector has our scan from %s; %d still held", MW.Ago and MW.Ago(t) or tostring(t), #d.held)
      break
    end
  end
  if not ours then return end   -- a guildmate's "got it": nothing of ours
  if sending == t then sending = nil end
  Record.SendHeld()
end

---------------------------------------------------------------------------------------------------------------------
-- Feedback. The owner, 6 Dec 2026: "why can't the addons themselves collect feedback". /mw feedback <text> holds a
-- note (with the add-ons' versions) on this copy and sends it to the collector, the owner's, when one is heard; the
-- collector keeps it (MarketwrightDB.notesIn), says it in chat, and answers "got it", and only then is it dropped here.
--   B "t\tby\tversions\ttext"     b "by\tt"

local function Versions()
  local get = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
  local out = {}
  for _, a in ipairs({ "Marketwright", "Craftwright" }) do
    local ok, v = pcall(get or function() end, a, "Version")
    if ok and v then out[#out + 1] = a .. " " .. tostring(v) end
  end
  return table.concat(out, ", ")
end
Record.Versions = Versions

-- the collector's: kept once (the same note may come again if our "got it" was lost), and said in chat when new
local function KeepNote(n)
  local d = DB()
  if not d then return false end
  d.notesIn = type(d.notesIn) == "table" and d.notesIn or {}
  for _, k in ipairs(d.notesIn) do if k.t == n.t and k.by == n.by then return false end end
  d.notesIn[#d.notesIn + 1] = n
  while #d.notesIn > Record.NOTES_KEPT do table.remove(d.notesIn, 1) end
  I.Log("record: feedback from %s (%s)", Short(n.by), n.v ~= "" and n.v or "versions not said")
  return true
end

function Record.HeardCollector()
  return collector and collectorAt and GetTime() - collectorAt <= Record.ANNOUNCE * 2 and collector or nil
end

-- every note still held, to the collector (cheap: small, and the collector keeps each once)
function Record.SendNotes()
  local S, d = MW.Sync, DB()
  if not (S and S.Send and d and type(d.notes) == "table" and d.notes[1]) then return 0 end
  if Record.Collector() or not Record.HeardCollector() then return 0 end
  for _, n in ipairs(d.notes) do
    local line = table.concat({ n.t, n.by, n.v or "", n.text }, "\t")
    S.Send(K_NOTE, Short(n.by) .. "@" .. n.t, function() return line end)
  end
  return #d.notes
end

-- /mw feedback <text>: "kept" on the collector, "sent" with one heard, "held" until one is
function Record.Note(text)
  text = strtrim(((text or ""):gsub("[%c]", " "))):sub(1, Record.NOTE_MAX)
  local d = DB()
  if text == "" or not d then return nil end
  local n = { t = I.Now(), by = MW.Me(), v = Versions(), text = text }
  if Record.Collector() then
    n.from = n.by
    KeepNote(n)
    return "kept"
  end
  d.notes = type(d.notes) == "table" and d.notes or {}
  for _, h in ipairs(d.notes) do if h.t >= n.t then n.t = h.t + 1 end end   -- two in one second: each its own
  d.notes[#d.notes + 1] = n
  while #d.notes > Record.NOTES_HELD do table.remove(d.notes, 1) end
  -- a note goes with the errors the add-ons caught (Errors.lua): what was wrong is often one of them
  if MW.Errors then pcall(MW.Errors.Send, true) end
  return Record.SendNotes() > 0 and "sent" or "held"
end

local function GotNote(sender, text)
  if not Record.Collector() then return end
  local t, by, v, note = text:match("^(%d+)\t([^\t]*)\t([^\t]*)\t(.+)$")
  t = tonumber(t)
  if not t then return end
  by = by ~= "" and by or sender
  local n = { t = t, by = by, v = v, text = note:sub(1, Record.NOTE_MAX), from = sender }
  if KeepNote(n) then
    MW.Say(("feedback from %s%s: %s"):format(Short(by), v ~= "" and (" (" .. v .. ")") or "", n.text))
  end
  local S = MW.Sync
  if S and S.Send then S.Send(K_NOTE_GOT, Short(by) .. "@" .. t, function() return by .. "\t" .. t end) end
end

local function GotNoteAck(sender, text)
  local name, t = text:match("^([^\t]+)\t(%d+)$")
  t = tonumber(t)
  local d = DB()
  if not (name and t and d and type(d.notes) == "table") or not MW.IsMe(name) then return end
  for i, n in ipairs(d.notes) do
    if n.t == t then
      table.remove(d.notes, i)
      I.Log("record: %s has our feedback; %d still to send", Short(sender), #d.notes)
      return
    end
  end
end

-- What /mw feedback with nothing after it says: the collector, what it has; anyone else, how to use it.
function Record.NoteLines(all)
  local d = DB() or {}
  local out = {}
  if Record.Collector() then
    local got = type(d.notesIn) == "table" and d.notesIn or {}
    if not got[1] then return { "no feedback yet." } end
    local show = all and #got or math.min(10, #got)
    out[1] = ("feedback, newest first (%d of %d%s):"):format(show, #got, show < #got and "; /mw feedback all" or "")
    for i = #got, #got - show + 1, -1 do
      local n = got[i]
      out[#out + 1] = ("%s, %s%s: %s"):format(MW.Ago(n.t), Short(n.by), (n.v or "") ~= "" and (" (" .. n.v .. ")") or "", n.text)
    end
    return out
  end
  out[1] = "/mw feedback <what's wrong, or an idea>: sends it to whoever makes Marketwright, with your add-on versions."
  local held = type(d.notes) == "table" and #d.notes or 0
  if held > 0 then out[#out + 1] = ("%d waiting to send. They go on their own once they can."):format(held) end
  out[#out + 1] = "Errors the add-ons catch go too, on their own: /mw errors lists them."
  return out
end

function Record.Announce()
  local S = MW.Sync
  if not (Record.Collector() and S and S.Send and S.On and S.On()) then return end
  S.Send(K_COLLECT, "K", function() return MW.MarketKey() end)
end

---------------------------------------------------------------------------------------------------------------------

function Record.Start()
  MW.Brain = Record.Brain()
  Record.Acked()
  -- every item in the house's list, not only those Marketwright prices (MW.OnLook's): see MW.NoteBrowse
  if MW.OnBrowseAll then MW.OnBrowseAll(function(ids) pcall(Record.Looked, ids, "browse") end, "record") end
  local A = MW.AH
  if A and A.OnSwept then A.OnSwept(function(took, seen, whole) pcall(Record.Swept, took, seen, whole) end) end
  if A and A.OnResults then A.OnResults(function(kind, id, ls, full) pcall(Record.Searched, kind, id, ls, full) end) end
  local S = MW.Sync
  if S and S.Register then
    S.Register(K_COLLECT, GotCollect)
    S.Register(K_HELD, GotHeld)
    S.Register(K_GOT, GotAck)
    S.Register(K_FORGE_ASK, GotForgeAsk)
    S.Register(K_FORGE, GotForge)
    S.Register(K_NOTE, GotNote)
    S.Register(K_NOTE_GOT, GotNoteAck)
    S.Register(K_HELD_B, GotHeldB)
    S.Register(K_GOT_B, GotAckB)
  end
  if Record.Collector() then
    I.Log("record: collecting for the Forge (outbox %d batches)", #(Outbox() and Outbox().b or {}))
    C_Timer.After(15, Record.Announce)
    C_Timer.NewTicker(Record.ANNOUNCE, Record.Announce)
  end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("PLAYER_LOGOUT")
ev:RegisterEvent("AUCTION_HOUSE_CLOSED")
ev:SetScript("OnEvent", function(_, e)
  if e == "PLAYER_LOGIN" then
    local ok, err = pcall(Record.Start)
    if not ok then I.Log("record: %s", tostring(err)) if MW.Caught then MW.Caught(err, "record") end end
  else
    pcall(Record.SweepCut)        -- a sweep the house closed on: what it reached
    pcall(Record.FlushSearches)   -- the saved file is written after logout (and a /reload)
  end
end)

-- for tests
function Record.Reset() mem, heldSeen, qkey = {}, {}, nil cur, qlines, qfirst, qlast, recorded, collector, collectorAt, sending, sendingB = nil, {}, nil, nil, {}, nil, nil, nil, nil end
