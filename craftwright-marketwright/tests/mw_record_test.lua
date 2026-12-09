-- The record kept for the Forge (Marketwright/Record.lua, docs/forge-link.md). The collector (the copy with the
-- Forge's MarketwrightBrain loaded) writes sweeps' changes, searches with their sellers, and every scan into
-- MarketwrightDB.outbox, and drops what the Forge says it has. Everyone else holds their last 10 scans and sends them
-- to a collector over guild sync, dropping each once the collector says it has it. The owner, 5 Dec 2026: "Limit
-- theirs to enough to hold like 10 scans and then it can start dumping old ones at that point. As it shares with me
-- it purges from theirs".
dofile(TEST_ROOT .. "/stubs.lua")
local failures = 0
local function check(cond, msg) if not cond then failures = failures + 1 print("FAIL: " .. msg) end end

C_ChatInfo = C_ChatInfo or {}
C_ChatInfo.RegisterAddonMessagePrefix = function() return true end
C_ChatInfo.SendAddonMessage = function() return 0 end
function IsInGuild() return true end

COMMODITY = {}
C_AuctionHouse = C_AuctionHouse or {}
local A = C_AuctionHouse
A.IsThrottledMessageSystemReady = function() return true end
A.MakeItemKey = function(id) return { itemID = id, itemLevel = 0, itemSuffix = 0 } end
A.SendSearchQuery = function() end
A.GetItemKeyInfo = function() return { isCommodity = true } end
A.GetNumCommoditySearchResults = function(id) return #(COMMODITY[id] or {}) end
A.GetCommoditySearchResultInfo = function(id, i)
  local r = COMMODITY[id][i]
  return { unitPrice = r[1], quantity = r[2], auctionID = 100 + i, owners = r[3], timeLeftSeconds = r[4] }
end
A.HasFullCommoditySearchResults = function() return true end

-- the collector: the Forge's add-on, loaded first
MarketwrightBrain = { v = 1, collector = true }
for _, f in ipairs({ "Marketwright.lua", "Kit.lua", "AH.lua", "Inventory.lua", "Sync.lua", "Record.lua", "Recipes.lua", "Crafters.lua", "History.lua", "Settings.lua" }) do
  assert(loadfile(MW_ROOT .. "/" .. f))("Marketwright", {})
end
local MW = Marketwright
local R = MW.Record
-- guild sync as the record uses it: what's sent, and the handlers for the three new kinds
local SENT, HANDLER = {}, {}
local register = MW.Sync.Register
MW.Sync.Register = function(kind, fn) HANDLER[kind] = fn return register(kind, fn) end
MW.Sync.Send = function(kind, key, make) SENT[#SENT + 1] = { kind = kind, key = key, text = make(), urgent = true } end
MW.Sync.SendLater = function(kind, key, make) SENT[#SENT + 1] = { kind = kind, key = key, text = make() } end
MW.Sync.SendSoon = function(kind, key, make, done) SENT[#SENT + 1] = { kind = kind, key = key, text = make(), soon = true, done = done } end
MW.Sync.On = function() return true end
FireEvent("ADDON_LOADED", "Marketwright")
MarketwrightDB.autoScan = false
FireEvent("PLAYER_LOGIN")
Advance(0.1)
check(R.Collector() and MW.Brain == MarketwrightBrain, "the Forge's add-on: a collector")
check(HANDLER.K and HANDLER.X and HANDLER.x and HANDLER.f and HANDLER.F, "the new kinds are listened for")
local O = MarketwrightDB.outbox
-- what was sent of one kind
local function sent(k)
  local out = {}
  for _, x in ipairs(SENT) do if x.kind == k then out[#out + 1] = x end end
  return out
end
local function batches(k)
  local out = {}
  for _, b in ipairs(MarketwrightDB.outbox.b) do if not k or b.k == k then out[#out + 1] = b end end
  return out
end
local function text(b) return MW.I.Unpack(b.enc, b.data) end
local function lines(b)
  local out, head = {}, nil
  for l in (text(b) .. "\n"):gmatch("([^\n]*)\n") do if head == nil then head = l elseif l ~= "" then out[#out + 1] = l end end
  return head, out
end
local function has(list, x) for _, v in ipairs(list) do if v == x then return true end end return false end

-- "I collect", a moment after logging in
Advance(16)
local said
for _, x in ipairs(SENT) do if x.kind == "K" and x.text == MW.MarketKey() then said = true end end
check(said, "says it collects")

-- sweeps: the first has every item, the next only what changed, and what's gone as listed 0
FireEvent("AUCTION_HOUSE_SHOW")
local sweeping, pages = nil, 3
MW.AH.Sweeping = function() return sweeping end
MW.AH.LastSweep = function() return GetTime(), 40, 3, pages end
local function key(id) return { itemID = id, itemLevel = 0, itemSuffix = 0 } end
local function sweep(at, list)
  sweeping = at
  -- two pages
  local half = math.ceil(#list / 2)
  local p1, p2 = {}, {}
  for i, e in ipairs(list) do
    local r = { itemKey = key(e[1]), minPrice = e[2], totalQuantity = e[3] }
    if i <= half then p1[#p1 + 1] = r else p2[#p2 + 1] = r end
  end
  MW.NoteBrowse(p1)
  MW.NoteBrowse(p2)
  sweeping = nil
  R.Swept(40, #list)
end
sweep(100, { { 2589, 50, 400 }, { 2592, 80, 200 }, { 4306, 120, 90 } })
local w = batches("w")
check(#w == 1, "a sweep: one batch")
local head, ls = lines(w[1])
check(head:find("\tfull\t3\t2$") and #ls == 3 and has(ls, "2589,50,400"), "the first: every item (got " .. tostring(head) .. " / " .. table.concat(ls, " ") .. ")")
sweep(200, { { 2589, 50, 380 }, { 2592, 80, 200 }, { 14047, 60, 30 } })
w = batches("w")
head, ls = lines(w[2])
check(head:find("\tchanges\t") and #ls == 3 and has(ls, "2589,50,380") and has(ls, "14047,60,30") and has(ls, "4306,0,0"),
  "the next: what changed, what's new, what's gone (got " .. table.concat(ls, " ") .. ")")
check(not has(ls, "2592,80,200"), "unchanged: left out")
-- your own browsing (no sweep): nothing recorded
local nw = #batches("w")
MW.NoteBrowse({ { itemKey = key(2589), minPrice = 10, totalQuantity = 1 } })
R.Swept(1, 1)
check(#batches("w") == nw, "your own browsing: not a sweep, nothing recorded")
-- a sweep cut short (you searched): what it reached is kept as a part sweep, and nothing it didn't reach is gone.
-- The owner, 6 Dec: "sweeps obviously cover x amount then may be restarted/cut off, it should obviously know that we
-- only have data for x items that the sweep picked up"
sweeping = 300
MW.NoteBrowse({ { itemKey = key(2589), minPrice = 1, totalQuantity = 1 } })
sweeping = nil
sweep(400, { { 2589, 50, 380 }, { 2592, 80, 200 }, { 14047, 60, 30 } })
w = batches("w")
head, ls = lines(w[#w - 1])
check(head:find("\tpart\t") and #ls == 1 and ls[1] == "2589,1,1", "a cut sweep: kept as a part sweep (got " .. tostring(head) .. " / " .. table.concat(ls, " ") .. ")")
head, ls = lines(w[#w])
check(head:find("\tchanges\t") and #ls == 1 and ls[1] == "2589,50,380", "the whole sweep after it: compared with what's known (got " .. table.concat(ls, " ") .. ")")
-- an item the game hasn't described yet (GetItemKeyInfo nil) is still in the house: recorded, never "gone". On 6 Dec
-- the sweeps had about 800 of 7,073 items and marked 300 to 580 a sweep gone that the full scan had listed.
local info = A.GetItemKeyInfo
A.GetItemKeyInfo = function(k) if k.itemID == 2592 then return nil end return info(k) end
sweep(500, { { 2589, 50, 380 }, { 2592, 80, 200 }, { 14047, 60, 30 } })
head, ls = lines(batches("w")[#batches("w")])
check(#ls == 0, "an item the game hasn't described: not gone (got " .. table.concat(ls, " ") .. ")")
sweep(600, { { 2589, 50, 380 }, { 2592, 80, 150 }, { 14047, 60, 30 } })
head, ls = lines(batches("w")[#batches("w")])
check(#ls == 1 and ls[1] == "2592,80,150", "an item the game hasn't described: its change is recorded (got " .. table.concat(ls, " ") .. ")")
A.GetItemKeyInfo = info
-- a sweep that ended part way (1 page of 62 on 6 Dec): what it reached is kept, what it didn't reach isn't gone
sweep(700, { { 2589, 50, 370 } })
head, ls = lines(batches("w")[#batches("w")])
check(head:find("\tpart\t") and #ls == 1 and ls[1] == "2589,50,370", "a sweep with a third of the items: a part sweep (got " .. tostring(head) .. " / " .. table.concat(ls, " ") .. ")")
sweep(800, { { 2589, 50, 370 }, { 2592, 80, 150 }, { 14047, 60, 30 } })
head, ls = lines(batches("w")[#batches("w")])
check(head:find("\tchanges\t") and #ls == 0, "the next whole sweep: nothing changed since (got " .. table.concat(ls, " ") .. ")")
-- the house closed mid-sweep: what it reached is kept
sweeping = 900
MW.NoteBrowse({ { itemKey = key(14047), minPrice = 60, totalQuantity = 25 } })
FireEvent("AUCTION_HOUSE_CLOSED")
sweeping = nil
head, ls = lines(batches("w")[#batches("w")])
check(head:find("\tpart\t") and #ls == 1 and ls[1] == "14047,60,25", "closed mid-sweep: kept (got " .. tostring(head) .. " / " .. table.concat(ls, " ") .. ")")
FireEvent("AUCTION_HOUSE_SHOW")
-- cut off on its last page, with 9 of 10 items reached: the tenth isn't gone
local ten = {}
for i = 1, 10 do ten[i] = { 20000 + i, 10, 5 } end
sweep(1000, ten)
sweeping = 1100
local nine = {}
for i = 1, 9 do nine[i] = { itemKey = key(20000 + i), minPrice = 10, totalQuantity = 4 } end
MW.NoteBrowse(nine)
sweeping = nil
R.SweepCut()
head, ls = lines(batches("w")[#batches("w")])
check(head:find("\tpart\t") and #ls == 9 and not has(ls, "20010,0,0"), "cut off near the end: nothing called gone (got " .. table.concat(ls, " ") .. ")")

-- searches: every listing with who sells it and its time left; only when they changed; as one batch
COMMODITY[2589] = { { 48, 20, { "Abe", "Bo" }, 7200 }, { 50, 100, { "player" }, 172800 } }
MW.AH.Search(2589)
FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 2589)
MW.AH.Search(2589)
FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 2589)   -- the same again
COMMODITY[2589][1][2] = 15
MW.AH.Search(2589)
FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 2589)
check(#batches("q") == 0, "searches wait to go as one batch")
FireEvent("AUCTION_HOUSE_CLOSED")
local q = batches("q")
check(#q == 1, "the house closed: they go in")
head, ls = lines(q[1])
check(#ls == 2, "two searches: the repeat left out (got " .. #ls .. ")")
check(ls[1] and ls[1]:find("^%d+,2589,c,48:20:Abe/Bo:7200;50:100:player:172800$"), "sellers and time left kept (got " .. tostring(ls[1]) .. ")")
check(ls[2] and ls[2]:find(",48:15:Abe/Bo:7200;"), "the change (got " .. tostring(ls[2]) .. ")")
-- past Q_MAX they go in at once
R.Q_MAX = 2
for i = 1, 2 do COMMODITY[2592] = { { 80 + i, 5, { "Cy" }, 600 } } MW.AH.Search(2592) FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 2592) end
check(#batches("q") == 2, "past the most at once: in")
R.Q_MAX = 400
-- at most ROWS_MAX listings
local many = {}
for i = 1, 80 do many[i] = { 100 + i, 1, { "Dee" }, 600 } end
COMMODITY[4306] = many
MW.AH.Search(4306) FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 4306)
R.FlushSearches()
head, ls = lines(batches("q")[#batches("q")])
local n = 0
for _ in ls[1]:gmatch(";") do n = n + 1 end
check(n + 1 == R.ROWS_MAX, "the cheapest " .. R.ROWS_MAX .. " kept (got " .. (n + 1) .. ")")

-- our scan: its prices and its listings
local m = MW.I.Market()
m.items, m.scanAt, m.auctions, m.itemCount = "2589,50,400,55\n2592,80,200,90", 5000, 600, 2
m.prev = { t = 5000, enc = "csv", data = "key,count,buyout,minBid,timeLeft,owner\n2589,20,1000,0,4,Abe\n2592,5,400,0,3,Bo", veryLong = 4 }
R.Scanned(m)
local s, p = batches("s"), batches("p")
check(#s == 1 and #p == 1, "a scan: its prices and its listings")
head, ls = lines(s[1])
check(head == table.concat({ MW.MarketKey(), 5000, 600, 2, MW.Me() }, "\t") and #ls == 2, "prices: as guild sync sends them (got " .. head .. ")")
head, ls = lines(p[1])
check(p[1].h == table.concat({ MW.MarketKey(), 5000, 4 }, "\t") and head == "key,count,buyout,minBid,timeLeft,owner"
  and ls[1] == "2589,20,1000,0,4,Abe" and #ls == 2, "listings, with their sellers, as the scan kept them (header beside)")
check(p[1].data == m.prev.data, "not packed again")
R.Scanned(m)
check(#batches("s") == 1, "the same scan twice: once")

-- a guildmate's scan, live or held: recorded once, and "got it" back to them
SENT = {}
local mate = table.concat({ MW.MarketKey(), 6000, 700, 3, "Mate-Realm" }, "\t") .. "\n2589,49,410,55"
HANDLER.X("Mate", mate)
check(#batches("s") == 2 and batches("s")[2].by == "Mate-Realm", "a held scan from a guildmate: recorded")
check(SENT[1] and SENT[1].kind == "x" and SENT[1].text == "Mate-Realm\t6000", "and the guildmate told it's here")
HANDLER.X("Mate", mate)
check(#batches("s") == 2, "the same one again: not twice")
check(#SENT == 2, "but told again (their last word may not have reached them)")

-- what the Forge has is dropped, for this outbox only
local before = #MarketwrightDB.outbox.b
local id = MarketwrightDB.outbox.id
MarketwrightBrain.outbox, MarketwrightBrain.acked = id + 1, 3
check(R.Acked() == 0 and #MarketwrightDB.outbox.b == before, "another outbox's word: nothing dropped")
MarketwrightBrain.outbox = id
local third = MarketwrightDB.outbox.b[3].n
MarketwrightBrain.acked = third
check(R.Acked() == 3 and #MarketwrightDB.outbox.b == before - 3 and MarketwrightDB.outbox.b[1].n == third + 1, "the Forge's first three: dropped")
local bytes = 0
for _, b in ipairs(MarketwrightDB.outbox.b) do bytes = bytes + #b.data end
check(MarketwrightDB.outbox.bytes == bytes, "its size kept right")
-- full: the oldest go
R.OUTBOX_MAX = bytes + 10
R.Add("w", "x", { string.rep("1", 40) })
check(MarketwrightDB.outbox.bytes <= R.OUTBOX_MAX and MarketwrightDB.outbox.b[#MarketwrightDB.outbox.b].data:find("1111"), "full: the oldest dropped, the newest kept")
R.OUTBOX_MAX = 12 * 1024 * 1024

-- not a collector: nothing recorded; our scans held, at most 10, and sent to a collector one at a time
MarketwrightBrain = nil
R.Reset()
local nb = #MarketwrightDB.outbox.b
sweep(500, { { 2589, 50, 380 } })
check(#MarketwrightDB.outbox.b == nb, "not a collector: no record")
SENT = {}
for i = 1, 12 do
  m.scanAt, m.items = 7000 + i, "2589," .. (40 + i) .. ",10,50"
  R.Scanned(m)
end
local held = MarketwrightDB.held
check(#held == 10 and held[1].t == 7003 and held[10].t == 7012, "10 held, the oldest dropped (got " .. #held .. ", first " .. tostring(held[1] and held[1].t) .. ")")
check(#SENT == 0, "no collector heard: nothing sent")
HANDLER.K("Boss", MW.MarketKey())
local X = sent("X")
check(#X == 1 and not X[1].urgent and X[1].text:find("^[^\n]*\t7003\t"), "a collector: the oldest sent, behind anything else waiting")
HANDLER.K("Boss", "another market")
check(#sent("X") == 1, "a collector for another market: not to them")
-- their "got it" for someone else: nothing
HANDLER.x("Boss", "Someone-Else\t7003")
check(#MarketwrightDB.held == 10, "another's 'got it': ours stay")
HANDLER.x("Boss", MW.Me() .. "\t7003")
check(#MarketwrightDB.held == 9 and MarketwrightDB.held[1].t == 7004, "got it: dropped from ours")
X = sent("X")
check(#X == 2 and X[2].text:find("\t7004\t"), "and the next one goes")
-- the collector gone quiet a long while: not sent
Advance(R.ANNOUNCE * 2 + 1)
SENT = {}
HANDLER.x("Boss", MW.Me() .. "\t7004")
check(#SENT == 0 and #MarketwrightDB.held == 8, "the collector not heard for 20 minutes: kept, not sent")

-- a guildmate's live scan through guild sync itself (S): recorded by a collector, and "got it" back
MarketwrightBrain = { v = 1, collector = true }
R.Reset()
C_EncodingUtil = { CompressString = function(x) return x end, EncodeBase64 = function(x) return x end,
                   DecodeBase64 = function(x) return x end, DecompressString = function(x) return x end }
SENT = {}
local live = table.concat({ MW.MarketKey(), 8000, 700, 1, "Mate2-Realm" }, "\t") .. "\n2589,47,400,55"
local nS = #batches("s")
FireEvent("CHAT_MSG_ADDON", "Marketwright1", "77:1:1:S" .. live, "GUILD", "Mate2-Realm")
check(#batches("s") == nS + 1 and batches("s")[nS + 1].by == "Mate2-Realm", "a live scan from a guildmate: recorded")
local acked
for _, x in ipairs(SENT) do if x.kind == "x" and x.text == "Mate2-Realm\t8000" then acked = true end end
check(acked, "and they're told it's here, so they drop it from what they hold")

-- the Forge's figures, out to guildmates: they say what they have (f), the collector sends its own when newer (F)
local key = MW.MarketKey()
local T = SERVER   -- the brain's time, as the Forge wrote it
MarketwrightBrain = { v = 1, collector = true, at = T, markets = { [key] = {
  [2589] = { sold = 412.4, hrs = 31.5, est = 0.2, paid = 164.6 },      -- what really sold lately: a line of its own
  [3000] = { sold = 10, hrs = 5 },
  [3001] = { sold = 7, hrs = 5, usual = 1234, udays = 9, paid = 1500 },             -- its usual price, no est: est goes as 0
  [3002] = { sold = 8, hrs = 5, est = 0.5, usual = 99.6, udays = 20 },
  [5555] = { sold = 5000, hrs = 0.5, paid = 10 },     -- half an hour: not sent
} } }
MW.Brain = MarketwrightBrain
R.Reset()
SENT = {}
HANDLER.f("Mate", key .. "\t0")
local F = sent("F")
check(#F == 1 and F[1].soon and not F[1].urgent, "a guildmate with none: the figures go, ahead of the prices and counts waiting")
local function logged(text)
  for _, l in ipairs(MW.LogLines()) do if tostring(type(l) == "table" and (l.text or l[2] or l[1]) or l):find(text, 1, true) then return true end end
  return false
end
check(logged("the Forge's figures sent to the guild (Mate asked)") and not logged("the Forge's figures are out to the guild"),
  "the log says they're on their way, and not yet that they're out")
F[1].done()
check(logged("the Forge's figures are out to the guild, all of them"), "and says so once the last of them is sent")
check(F[1] and F[1].text == key .. "\t" .. T .. "\n2589,412.4,32,0.2\n3000,10,5\n3001,7,5,0,1234,9\n3002,8,5,0.5,100,20"
  .. "\np2589,165\np3001,1500",
  "the market, the time, and each item watched 2 hours (got " .. tostring(F[1] and F[1].text) .. ")")
HANDLER.f("Mate", key .. "\t" .. T)
HANDLER.f("Mate", "another market\t0")
check(#sent("F") == 1, "a guildmate with these already, or of another market: nothing")
HANDLER.F("Boss", key .. "\t" .. (T + 500) .. "\n2589,1,40")
check(MW.ForgeSold(2589) == 412.4 and not (MarketwrightDB.forge and MarketwrightDB.forge[key]), "the collector keeps its own, not what it hears")

-- a guildmate: asks when it hears the collector, keeps what comes
MarketwrightBrain = nil
MW.Brain = nil
R.Reset()
MarketwrightDB.forge = nil
SENT = {}
HANDLER.K("Boss", key)
local f = sent("f")
check(#f == 1 and f[1].text == key .. "\t0", "the collector heard: says it has none (got " .. tostring(f[1] and f[1].text) .. ")")
check(MW.ForgeItems() == nil, "none yet")
HANDLER.F("Boss", F[1].text)
local got = MarketwrightDB.forge and MarketwrightDB.forge[key]
check(got and got.at == T and got.items[2589].sold == 412.4 and got.items[2589].hrs == 32 and got.items[2589].est == 0.2
  and got.items[3000].sold == 10 and got.items[3000].est == nil and not got.items[5555], "kept, item by item")
check(got.items[3001].usual == 1234 and got.items[3001].udays == 9 and got.items[3001].est == 0 and got.items[3002].usual == 100
  and got.items[3002].est == 0.5 and got.items[2589].usual == nil, "and the usual price, the same as the collector's (got " .. tostring(got.items[3001].usual) .. ")")
check(got.items[2589].paid == 165 and got.items[3001].paid == 1500 and got.items[3000].paid == nil
  and MW.ForgePaid(2589) == 165 and MW.ForgePaid(3000) == nil, "and what really sold lately")
-- a copy from before that read each line with its usual price at the end: the lines it knows read as before
local before = {}
for id, sold, hrs, est, rest in F[1].text:gmatch("\n(%d+),([%d%.]+),(%d+),?([%d%.]*)([^\n]*)") do
  before[tonumber(id)] = rest:match("^,(%d+),(%d+)$") or false
end
check(before[3001] == "1234" and before[3002] == "100" and before[2589] == false and before[165] == nil and before[1500] == nil,
  "an older copy reads the usual prices as before, and nothing from the new lines")
-- a copy from before the usual price read "id,sold,hrs[,est]" and stopped: what it gets now still reads that way
local old = {}
for id, sold, hrs, est in F[1].text:gmatch("\n(%d+),([%d%.]+),(%d+),?([%d%.]*)") do old[tonumber(id)] = { tonumber(sold), tonumber(hrs), tonumber(est) } end
check(old[3001] and old[3001][1] == 7 and old[3001][3] == 0 and old[3002][3] == 0.5, "an older copy reads the same figures from it")
local sold, hrs = MW.ForgeSold(2589)
check(sold == 412.4 and hrs == 32, "and the tooltip and Craftwright read them (got " .. tostring(sold) .. ")")
HANDLER.F("Boss", key .. "\t" .. (T - 1000) .. "\n2589,1,40")
HANDLER.F("Boss", "another market\t" .. (T + 900) .. "\n2589,1,40")
check(MW.ForgeSold(2589) == 412.4 and not MarketwrightDB.forge["another market"], "older ones, or another market's: not kept")
SENT = {}
HANDLER.K("Boss", key)
f = sent("f")
check(#f == 1 and f[1].text == key .. "\t" .. T, "the next time: says what it has")
HANDLER.F("Boss", key .. "\t" .. (T + 900) .. "\n2589,300,40")
check(MW.ForgeSold(2589) == 300 and MarketwrightDB.forge[key].at == T + 900, "newer ones: kept in their place")
MarketwrightDB.forge[key].at = SERVER - MW.FORGE_STALE + 60
check(MW.ForgeSold(2589) == 300, "under 3 days old: used")
MarketwrightDB.forge[key].at = SERVER - MW.FORGE_STALE - 60
check(MW.ForgeItems() == nil and MW.ForgeSold(2589) == nil, "over 3 days old (the collector not playing): set aside")
MarketwrightDB.forge = nil

print(failures == 0 and "RECORD OK" or ("RECORD FAILS " .. failures))
