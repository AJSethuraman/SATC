-- Sharing with guildmates who have Marketwright, over the guild's hidden addon channel. Nothing to set up: copies in
-- the same guild find each other.
--
--   After each scan: its prices (every item's lowest, listed, typical) and the sales counted since the scan before.
--   On login: a hello, with the newest scan you have and the sales you've counted; guildmates send back what's newer
--   or missing (one of them, after a moment, so it isn't sent many times over).
-- Received prices count when they're newer than yours. Received sales count once, and not for hours you already
-- counted yourself (two people scanning the same hours saw the same sales).
-- What goes out is compressed and paced to what the server allows an addon (a message a second, after a burst of
-- ten), so nothing is held back or lost. A full set of prices is about 300 messages: 5 minutes or so. A newer set
-- replaces an older one still waiting to go, yours or a guildmate's.

local MW = Marketwright
local I = MW.I
local Sync = {}
MW.Sync = Sync

local PREFIX = "Marketwright1"
local VERSION = "1"
local PIECE = 238         -- text per message: with "9999:9999:9999:" in front, under the limit of 255
local MSG_RATE = 1        -- messages a second: what the server gives back to each addon
local MSG_BURST = 8       -- of the 10 it allows at once
local STALE = 90          -- an unfinished incoming message is dropped when nothing more of it comes for this long
local ASK_AGAIN = 600     -- and then we say hello again (no more often than this), so whoever has it sends it

local queue = {}          -- outgoing messages, in order
local groups = {}         -- [message id] = { kind, key, scanAt, sent, again }, for what's still in the queue
local tokens, lastFill = MSG_BURST, nil
local outId = math.random(1, 9999)   -- so a relog's messages don't share ids with ones still being put together
local askedAt
local incoming = {}       -- [sender .. "#" .. id] = { total, parts, got, at }
local peers = {}          -- [name] = last heard (GetTime())
-- What guildmates sent, and when (GetTime()), so we don't send it again to someone who said hello before that. Until
-- 11 Dec 2026 this was emptied at every hello and reply, so a second hello made a timer still waiting forget it.
local heard = { snapshot = 0, snapshotAt = 0, pairs = {} }
local HOLD = 5            -- while a guildmate's prices are coming in after a hello, ours wait: looked at again this often
local helloAt
local pausedUntil = 0     -- nothing goes out before this (GetTime()): the chat server's away, or a send failed
local chatDown = false    -- the game says it lost the chat server (addon messages go through it)
local fails = 0

local function DB() return I.DB() end
local function On() local d = DB() return d and d.sync ~= false and IsInGuild and IsInGuild() end

local function Short(name) return (name or ""):gsub("%-.*$", "") end
-- Whether a message on the guild channel is our own, coming back. The channel names a sender in full ("Jesus Macy"
-- on Forever), while the game names this character by first name ("Jesus"), so the name it comes back under is
-- learned from the first of our own messages heard (it's what we sent, to the letter), and kept.
local sentRecent = {}   -- [text] = when sent, for a minute
local selfName
local function SelfKey() return (UnitGUID and UnitGUID("player")) or (UnitName and UnitName("player")) or "?" end
local function IsMe(sender)
  if not selfName then
    local db = I.DB and I.DB()
    selfName = db and db.selfNames and db.selfNames[SelfKey()] or nil
  end
  if selfName and sender == selfName then return true end
  return Short(sender) == (UnitName and UnitName("player") or "")
end

function Sync.Peers()
  local out = {}
  for name, t in pairs(peers) do if GetTime() - t < 3600 then out[#out + 1] = name end end
  table.sort(out)
  return out
end

---------------------------------------------------------------------------------------------------------------------
-- Sending

-- Take what's waiting to go out of the queue when keep(group) says no.
local function Drop(keep)
  local out, dropped = {}, 0
  for _, msg in ipairs(queue) do
    local id = tonumber(msg:match("^(%d+):"))
    local g = groups[id]
    if g and not keep(g) then dropped = dropped + 1 else out[#out + 1] = msg end
  end
  if dropped > 0 then
    queue = out
    for id, g in pairs(groups) do if not keep(g) then groups[id] = nil end end
  end
  return dropped
end

local function Queued(key)
  for _, g in pairs(groups) do if g.key == key then return g end end
end

-- Queue something to send, unless it's on its way already. If part of it went out before someone asked (they
-- missed that part: they've just logged in), it goes again once it's done, from the start, rather than starting over
-- now for everyone else.
-- urgent: true goes ahead of everything but what's urgent already (small, and wanted now: a hello, "I collect");
-- "soon" goes behind those and ahead of the rest (the Forge's figures: a few hundred messages, and a guildmate who logs
-- off before the sales counts ahead of them are out never gets them. 8 Dec 2026: a hello had queued about 55 sets of
-- counts, some 40 minutes of sending, and the figures went to the back). "soon" also waits for what is partway out
-- already: a few hundred messages in the middle of it are a silence longer than STALE, so every guildmate dropped the
-- part they had and the rest went out for nothing. done(): called once the last of it is sent.
local function Queue(kind, key, make, scanAt, urgent, done)
  if not On() or (MW.On and not MW.On()) then return end   -- Marketwright turned off: nothing of ours goes out
  local g = Queued(key)
  if g then
    if (g.sent or 0) > 0 and not g.again then
      g.again = make
      I.Log("sync: %s is partway out; again from the start once it's done", key)
    end
    return
  end
  local text = make()
  if not text then return end
  local enc, data = I.Pack(text)
  if enc ~= "deflate+base64" then return end   -- needs the client's compression, so nothing odd goes down the channel
  local body = kind .. data
  outId = outId % 9999 + 1
  local total = math.ceil(#body / PIECE)
  groups[outId] = { kind = kind, key = key, scanAt = scanAt, sent = 0, urgent = urgent, done = done }
  -- something small and wanted now goes ahead of a set of prices on its way (pieces can mix: each has its id)
  local at = #queue + 1
  if urgent then
    at = 1
    while queue[at] do
      local g = groups[tonumber(queue[at]:match("^(%d+):"))]
      if not (g and (g.urgent == true or (urgent == "soon" and (g.urgent or (g.sent or 0) > 0)))) then break end
      at = at + 1
    end
  end
  for i = 1, total do
    table.insert(queue, at + i - 1, outId .. ":" .. i .. ":" .. total .. ":" .. body:sub((i - 1) * PIECE + 1, i * PIECE))
  end
  I.Log("sync: queued %s, %d bytes in %d messages", kind, #body, total)
end

-- The send result: a number on newer clients (0 sent, 3 or 8 held back), a boolean and then the number on some,
-- true or nothing on older ones.
local HELD = { [3] = true, [8] = true }
local function Result(a, b)
  if type(a) == "number" then return a end
  if a == false then return type(b) == "number" and b or 9 end
  return 0
end

local function Pump()
  if not On() or (MW.On and not MW.On()) then
    -- sharing turned off (or out of the guild): nothing more goes out
    queue, groups = {}, {}
    return
  end
  local now = GetTime()
  if chatDown or now < pausedUntil then return end
  tokens = math.min(MSG_BURST, tokens + MSG_RATE * (now - (lastFill or now)))
  lastFill = now
  while queue[1] and tokens >= 1 do
    local msg = queue[1]
    local r = Result(C_ChatInfo.SendAddonMessage(PREFIX, msg, "GUILD"))
    if r == 0 then sentRecent[msg] = GetTime() end
    if HELD[r] then
      tokens = 0   -- the server is holding back: the same message again in a second
      return
    end
    if r ~= 0 then
      -- not sent, and not just held back: stop a while and try the same message again; after a few, let it go
      fails = fails + 1
      I.Log("sync: a message wasn't sent (%d), %d in a row: waiting", r, fails)
      if fails < 3 then pausedUntil = now + 30 * fails return end
    end
    fails = 0
    tokens = tokens - 1
    local id, i, total = msg:match("^(%d+):(%d+):(%d+):")
    local g = id and groups[tonumber(id)]
    if r ~= 0 and g then
      -- and the rest of what it was part of goes with it: nobody can put that together without this piece, so it
      -- isn't sent, and isn't said to be out (no done())
      local n = Drop(function(x) return x ~= g end)
      I.Log("sync: %s wasn't sent: gave up, %d messages left unsent", tostring(g.key), n)
    else
      table.remove(queue, 1)
    end
    if r == 0 and g then
      g.sent = tonumber(i)
      if i == total then
        groups[tonumber(id)] = nil
        if g.again then
          Queue(g.kind, g.key, g.again, g.scanAt, g.urgent, g.done)
        elseif g.done then
          local ok, err = pcall(g.done)
          if not ok then I.Log("sync: %s", tostring(err)) end
        end
      end
    end
  end
end

local function SnapshotText()
  local m = I.Market()
  if not (m and m.items and m.scanAt) then return nil end
  return table.concat({ MW.MarketKey(), m.scanAt, m.auctions or 0, m.itemCount or 0, m.from or MW.Me() }, "\t") .. "\n" .. m.items
end

local function PairText(id, pr)
  local sold = I.Unpack(pr.enc, pr.data)
  if not sold then return nil end
  return table.concat({ MW.MarketKey(), id, pr.a, pr.b, pr.by or "?", pr.v or "" }, "\t") .. "\n" .. sold
end

local function SendSnapshot()
  local m = I.Market()
  if not (m and m.scanAt) then return end
  -- an older set of prices still waiting to go isn't worth sending now
  Drop(function(g) return g.kind ~= "S" or g.scanAt == m.scanAt end)
  Queue("S", "S@" .. m.scanAt, SnapshotText, m.scanAt)
end

-- The listings that changed between our two scans: a guildmate counts the sales from them with their own rule, so a
-- better rule on their side needs only their update. Not kept, so not sent again later.
local DIFF_MAX = 600000   -- characters, before packing: past this it's left to the totals
local function SendDiff(id)
  local d = I.TakeDiff and I.TakeDiff(id)
  if not (d and d.text and d.text ~= "") then return end
  if #d.text > DIFF_MAX then I.Log("sync: changed listings too big to send (%d)", #d.text) return end
  Queue("D", "D@" .. id, function()
    return table.concat({ MW.MarketKey(), id, d.a, d.b, MW.Me(), d.veryLong or 4, I.SALES_V }, "\t") .. "\n" .. d.text
  end)
end

local function SendPair(id)
  Queue("P", "P@" .. id, function()
    local m = I.Market()
    local pr = m and m.pairs and m.pairs[id]
    return pr and PairText(id, pr)
  end)
end

-- Pairs we have, to send. In hello (all): also the ones whose hours were counted already from another pair, so
-- nobody sends them again; and the ones skipped as counted an older way, marked "~": an older copy doesn't match it
-- (it's sent again and skipped again), a current one does not match it either, so whoever has that sends it.
local function PairIds(all)
  local m = I.Market()
  local ids, seen = {}, {}
  for id in pairs(m and m.pairs or {}) do ids[#ids + 1] = id seen[id] = true end
  if all then
    for _, sp in ipairs(m and m.spans or {}) do
      if sp[3] and not seen[sp[3]] and I.Now() - sp[2] < I.SHARE_DAYS * I.DAY then ids[#ids + 1] = sp[3] seen[sp[3]] = true end
    end
    for id in pairs(m and m.skipPairs or {}) do if not seen[id] then ids[#ids + 1] = id .. "~" end end
  end
  table.sort(ids)
  return ids
end

local function SendHello(reply)
  local kind = reply and "h" or "H"
  Queue(kind, kind, function()
    local m = I.Market()
    return table.concat({ MW.MarketKey(), m and m.scanAt or 0, VERSION }, "\t") .. "\n" .. table.concat(PairIds(true), ",")
  end, nil, true)
  helloAt = GetTime()
end

-- For other addons (Craftwright): their own kinds of message over the same channel, paced the same.
--   Sync.Register(kind, fn)    fn(sender, text) for each message of that kind (one letter; S P D H h are taken)
--   Sync.Send(kind, key, make) sends make()'s text to the guild, ahead of any prices on their way; one per key at once
--   Sync.SendLater(kind, key, make)   the same, after them
--   Sync.SendSoon(kind, key, make, done)   the same, ahead of them and behind what Sync.Send sent; done() once it's out
--   Sync.OnHello(fn)           fn(sender) when a guildmate says hello on logging in: they may lack what you have
local custom, helloFns = {}, {}
function Sync.Register(kind, fn) custom[kind] = fn end
function Sync.Send(kind, key, make) Queue(kind, kind .. "@" .. key, make, nil, true) end
-- the same, behind whatever is waiting already (a held scan for the Forge's collector: big, and in no hurry)
function Sync.SendLater(kind, key, make) Queue(kind, kind .. "@" .. key, make) end
function Sync.SendSoon(kind, key, make, done) Queue(kind, kind .. "@" .. key, make, nil, "soon", done) end
function Sync.OnHello(fn) helloFns[#helloFns + 1] = fn end
function Sync.On() return On() and true or false end

-- After a scan of ours: tell guildmates, if any are around.
function Sync.Scanned(pairId)
  if not On() or not next(peers) then return end
  SendSnapshot()
  if pairId then
    SendDiff(pairId)
    SendPair(pairId)
  end
end

---------------------------------------------------------------------------------------------------------------------
-- Receiving

local function Header(text)
  local head, rest = text:match("^([^\n]*)\n?(.*)$")
  local f = {}
  for v in (head or ""):gmatch("[^\t]+") do f[#f + 1] = v end
  return f, rest or ""
end

local saidScan
local function GotSnapshot(sender, text)
  local f, items = Header(text)
  local market, scanAt, auctions, itemCount, by = f[1], tonumber(f[2]), tonumber(f[3]), tonumber(f[4]), f[5]
  if market ~= MW.MarketKey() or not scanAt then return end
  -- a scan stamped ahead of the server's clock is turned away before anything is done for it: until 6 Dec 2026 this
  -- came after the Drop below, so our own waiting prices went for a scan that was never used
  if scanAt > I.Now() + 300 then return end
  -- an older copy's scan of a neutral auction house, sent as your faction's: not this market's
  if not MW.Neutral() and MW.NeutralVisit(scanAt) then I.Log("sync: %s's scan was at a neutral auction house; left out", Short(by or sender)) return end
  if scanAt >= heard.snapshot then heard.snapshot, heard.snapshotAt = scanAt, GetTime() end
  -- ours waiting to go out is no newer than this: guildmates have this one now
  local n = Drop(function(g) return g.kind ~= "S" or (g.scanAt or 0) > scanAt end)
  for _, g in pairs(groups) do if g.kind == "S" and (g.scanAt or 0) <= scanAt then g.again = nil end end
  if n > 0 then I.Log("sync: %s sent newer prices; dropped ours (%d messages)", Short(by or sender), n) end
  local m = I.Market()
  -- a line in chat for each guildmate's scan that comes in (once, however many pass it on)
  local who = Short(by or sender)
  local newer = not m.scanAt or scanAt > m.scanAt
  if scanAt ~= saidScan and who ~= Short(MW.Me()) then
    saidScan = scanAt
    I.Say(who .. "'s scan from " .. MW.Ago(scanAt) .. " came in: " .. (BreakUpLargeNumbers and BreakUpLargeNumbers(itemCount or 0) or tostring(itemCount or 0))
      .. " items" .. (newer and ", prices now from it." or (". The prices you have are newer" .. ((m.from and m.from:gsub("%-.*$", "") ~= Short(MW.Me())) and (" (" .. m.from:gsub("%-.*$", "") .. "'s)") or " (yours)") .. ", so they stay.")))
  end
  -- the Forge's collector keeps every scan that comes in, newer or not (MW.Record)
  if MW.Record and MW.Record.GotScan then pcall(MW.Record.GotScan, by or Short(sender), scanAt, text) end
  if not newer then return end
  m.items, m.scanAt, m.auctions, m.itemCount, m.from = items, scanAt, auctions, itemCount, by or Short(sender)
  if MW.NoteDaily then MW.NoteDaily(items, scanAt) end
  if MW.History then MW.History.NoteSnapshot(items, scanAt) end
  I.ResetItems()
  I.Log("sync: prices from %s's scan", Short(by or sender))
  MW.Changed()
end

local toldOld = {}
local function GotPair(sender, text)
  local f, sold = Header(text)
  local market, id, a, b, by, v = f[1], f[2], tonumber(f[3]), tonumber(f[4]), f[5], tonumber(f[6])
  if market ~= MW.MarketKey() or not (id and a and b) or b <= a then return end
  local m = I.Market()
  if I.HasPair(m, id) then heard.pairs[id] = GetTime() return end
  if I.Now() - b > I.KEEP_DAYS * I.DAY or b - a > I.MAX_GAP then return end
  if not MW.Neutral() and (MW.NeutralVisit(a) or MW.NeutralVisit(b)) then heard.pairs[id] = GetTime() return end
  if (v or 1) < I.SALES_V then
    -- counted an older way: skipped. A copy counted the current way (from whoever scanned, if they've updated) is
    -- still welcome, so this one doesn't stop anyone sending theirs.
    m.skipPairs = m.skipPairs or {}
    m.skipPairs[id] = b
    local who = Short(sender)
    I.Log("sync: skipped %s's sales from an older Marketwright (%s)", who, id)
    if not toldOld[who] then
      toldOld[who] = true
      I.Say(who .. "'s Marketwright is older and counts sales too high, so their sales are skipped until they update. "
        .. "Their prices still come in.")
    end
    return
  end
  heard.pairs[id] = GetTime()
  if m.skipPairs then m.skipPairs[id] = nil end
  if I.AddSales(m, a, b, I.SoldFromText(sold), "from " .. Short(by or sender), id, by, v) then
    I.Prune(m)
    MW.Changed()
  end
end

-- A guildmate's changed listings: counted here, with this copy's rule.
local function GotDiff(sender, text)
  local head, body = text:match("^([^\n]*)\n?(.*)$")
  local f = {}
  for v in (head or ""):gmatch("[^\t]+") do f[#f + 1] = v end
  local market, id, a, b, by, veryLong = f[1], f[2], tonumber(f[3]), tonumber(f[4]), f[5], tonumber(f[6]) or 4
  if market ~= MW.MarketKey() or not (id and a and b) or b <= a then return end
  local m = I.Market()
  if I.HasPair(m, id) then heard.pairs[id] = GetTime() return end
  if I.Now() - b > I.KEEP_DAYS * I.DAY or b - a > I.MAX_GAP then return end
  if not MW.Neutral() and (MW.NeutralVisit(a) or MW.NeutralVisit(b)) then heard.pairs[id] = GetTime() return end
  local prev, cur = MW.DiffRows(body)
  local owners = (body or ""):find(":%d+:%d+:[^;|\n]", 1) ~= nil
  local sold = I.Sold(prev, cur, b - a, veryLong, owners)
  heard.pairs[id] = GetTime()
  if m.skipPairs then m.skipPairs[id] = nil end
  if I.AddSales(m, a, b, sold, "from " .. Short(by or sender) .. "'s listings", id, by, I.SALES_V) then
    I.Prune(m)
    MW.Changed()
  end
end

-- A guildmate said hello: send what they lack, after a moment, unless someone else does first.
local function GotHello(sender, text, reply)
  local f, list = Header(text)
  local market, scanAt, version = f[1], tonumber(f[2]) or 0, f[3]
  if market ~= MW.MarketKey() or version ~= VERSION then return end
  if not reply and (not helloAt or GetTime() - helloAt > 60) then SendHello(true) end
  if not reply then
    for _, fn in ipairs(helloFns) do
      local ok, err = pcall(fn, Short(sender))
      if not ok then I.Log("sync hello error: %s", tostring(err)) end
    end
  end
  local have = {}
  for id in (list or ""):gmatch("[^,]+") do have[id] = true end
  local since = GetTime()
  -- our prices, unless a guildmate has sent theirs since the hello and they're no older. A full set takes minutes and
  -- counts as heard only once the last of it is in, so while one that started after the hello is still coming in,
  -- ours waits: until 11 Dec 2026 every guildmate with a newer scan sent all of it to the one newcomer. It ends when
  -- theirs is in (no older: ours isn't sent), turns out older, or stops partway (dropped as stale): then ours goes.
  local function Prices()
    local m = I.Market()
    if not (m.scanAt and m.scanAt > scanAt + 60) then return end
    if heard.snapshot >= m.scanAt and heard.snapshotAt >= since then return end
    for _, e in pairs(incoming) do
      if e.kind == "S" and e.began >= since then C_Timer.After(HOLD, Prices) return end
    end
    SendSnapshot()
  end
  C_Timer.After(2 + math.random() * 6, function()
    Prices()
    for _, id in ipairs(PairIds()) do
      if not have[id] and (heard.pairs[id] or -1) < since then SendPair(id) end
    end
  end)
end

local function Got(sender, kind, text)
  peers[Short(sender)] = GetTime()
  if kind == "S" then GotSnapshot(sender, text)
  elseif kind == "P" then GotPair(sender, text)
  elseif kind == "D" then GotDiff(sender, text)
  elseif kind == "H" then GotHello(sender, text, false)
  elseif kind == "h" then GotHello(sender, text, true)
  elseif custom[kind] then
    local ok, err = pcall(custom[kind], Short(sender), text)
    if not ok then I.Log("sync %s error: %s", kind, tostring(err)) if MW.Caught then MW.Caught(err, "sync " .. kind) end end
  end
end

local function Piece(sender, msg)
  local id, i, total, part = msg:match("^(%d+):(%d+):(%d+):(.*)$")
  i, total = tonumber(i), tonumber(total)
  if not (id and i and total) or total > 2000 or i > total then return end
  local key = sender .. "#" .. id
  local e = incoming[key]
  if not e or e.total ~= total then e = { total = total, parts = {}, got = 0, at = GetTime(), began = GetTime() } incoming[key] = e end
  if not e.parts[i] then e.parts[i], e.got = part, e.got + 1 end
  if i == 1 then e.kind = part:sub(1, 1) end   -- the kind is the first letter of the first piece; the rest needs all of it
  e.at = GetTime()
  if e.got < total then return end
  incoming[key] = nil
  local body = table.concat(e.parts)
  local text = I.Unpack("deflate+base64", body:sub(2))
  if text then Got(sender, body:sub(1, 1), text) end
end

---------------------------------------------------------------------------------------------------------------------

local ev = CreateFrame("Frame")
ev:RegisterEvent("CHAT_MSG_ADDON")
ev:RegisterEvent("PLAYER_LOGIN")
-- the chat server (addon messages go through it): nothing goes out while it's away, and a moment after it's back
pcall(ev.RegisterEvent, ev, "CHAT_SERVER_DISCONNECTED")
pcall(ev.RegisterEvent, ev, "CHAT_SERVER_RECONNECTED")
function Sync.Paused() return chatDown or GetTime() < pausedUntil end
ev:SetScript("OnEvent", function(_, e, prefix, msg, channel, sender)
  if e == "CHAT_SERVER_DISCONNECTED" then
    chatDown = true
    I.Log("sync: the chat server is away; holding %d messages", #queue)
    return
  elseif e == "CHAT_SERVER_RECONNECTED" then
    chatDown = false
    pausedUntil = GetTime() + 10
    I.Log("sync: the chat server is back; sending again in 10 seconds")
    return
  end
  if e == "PLAYER_LOGIN" then
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then C_ChatInfo.RegisterAddonMessagePrefix(PREFIX) end
    C_Timer.After(12, function() if On() then SendHello(false) end end)
    return
  end
  if prefix ~= PREFIX or channel ~= "GUILD" then return end
  if sentRecent[msg] and sender ~= selfName and GetTime() - sentRecent[msg] < 60 then
    -- our own message back: that's the name we go by on the channel
    selfName = sender
    local db = I.DB and I.DB()
    if db then db.selfNames = db.selfNames or {} db.selfNames[SelfKey()] = sender end
    I.Log("sync: this character is %s on the guild channel", sender)
    if MW.LearnFullName then MW.LearnFullName(sender, "the guild channel") end
    return
  end
  if IsMe(sender) or not On() then return end
  local ok, err = pcall(Piece, sender, msg)
  if not ok then I.Log("sync error: %s", tostring(err)) end
end)

C_Timer.NewTicker(0.2, function()
  if queue[1] then Pump() end
  for t, at in pairs(sentRecent) do if GetTime() - at > 60 then sentRecent[t] = nil end end
  for key, e in pairs(incoming) do
    if GetTime() - e.at > STALE then
      -- the sender stopped partway (logged out, say): nothing of it is used; ask whoever has it now
      incoming[key] = nil
      I.Log("sync: %s stopped partway through a message (%d of %d): dropped", key:gsub("#.*$", ""), e.got, e.total)
      if On() and (not askedAt or GetTime() - askedAt > ASK_AGAIN) then
        askedAt = GetTime()
        SendHello(false)
      end
    end
  end
end)

function Sync.Busy() return #queue end
Sync.PIECE = PIECE
