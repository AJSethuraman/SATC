-- Marketwright: tests that fail against the code as it stands. Each asserts the correct behavior.
--   python3 /tmp/adv-mw/run.py /tmp/adv-mw/findings/test_findings.lua
-- One line a test: FINDING <name>: RED (fails, as found) or GREEN (passes). ERROR means the test itself broke.
--
-- Every test starts from a fresh fake client (the harness's stubs, loaded again) and a fresh copy of the addon.

local write = io.write
local MAILS_STUB

-- A fresh client and addon. opts.pre() runs after the stubs load and before the addon's files do.
local function Fresh(opts)
  opts = opts or {}
  Marketwright, MarketwrightDB = nil, nil
  ECHO = nil
  dofile(TEST_ROOT .. "/stubs.lua")
  -- chat lines are kept in PRINTS, not written out (this file prints one line a test)
  print = function(...)
    local t = {}
    for i = 1, select("#", ...) do t[#t + 1] = tostring(select(i, ...)) end
    PRINTS[#PRINTS + 1] = table.concat(t, " ")
  end
  local after0 = C_Timer.After
  C_Timer.After = function(d, fn) return after0(d > 0 and d or 1 / 60, fn) end   -- "next frame" is a frame later
  REPL, SENT = {}, {}
  C_AuctionHouse = {}
  C_AuctionHouse.ReplicateItems = function() C_Timer.After(1, function() FireEvent("REPLICATE_ITEM_LIST_UPDATE") end) end
  C_AuctionHouse.GetNumReplicateItems = function() return #REPL end
  C_AuctionHouse.GetReplicateItemInfo = function(i)
    local r = REPL[i + 1]
    if not r then return nil end
    return "name", 1, r[2], 1, true, 1, 1, 0, 0, r[3], 0, false, nil, r[5], r[5], 0, r[1], true
  end
  C_AuctionHouse.GetReplicateItemTimeLeft = function(i) return REPL[i + 1][4] end
  C_ChatInfo = {
    RegisterAddonMessagePrefix = function() return true end,
    SendAddonMessage = function(prefix, msg, channel)
      SENT[#SENT + 1] = msg
      if ECHO then ECHO(msg) end
      return 0
    end,
  }
  function IsInGuild() return true end
  -- compression stood in for by nothing at all, as the harness's own sync tests do
  C_EncodingUtil = { CompressString = function(s) return s end, EncodeBase64 = function(s) return s end,
                     DecodeBase64 = function(s) return s end, DecompressString = function(s) return s end }
  if opts.pre then opts.pre() end
  for _, f in ipairs({ "Marketwright.lua", "Kit.lua", "AH.lua", "Inventory.lua", "Sync.lua", "Recipes.lua", "Crafters.lua", "History.lua", "Charts.lua", "Settings.lua" }) do
    assert(loadfile(MW_ROOT .. "/" .. f))("Marketwright", {})
  end
  FireEvent("ADDON_LOADED", "Marketwright")
  MarketwrightDB.autoScan = false
  FireEvent("PLAYER_LOGIN")
  Advance(0.1)
  return Marketwright
end

local function Jump(sec) SERVER = SERVER + sec NOW = NOW + sec end

local function Scan(MW, rows)
  REPL = rows
  FireEvent("AUCTION_HOUSE_SHOW")
  MW.Scan(true)
  Advance(5)
  FireEvent("AUCTION_HOUSE_CLOSED")
end

-- A guildmate's addon message arriving, whole, in one piece.
local function Recv(from, id, body) FireEvent("CHAT_MSG_ADDON", "Marketwright1", id .. ":1:1:" .. body, "GUILD", from) end

-- The item tooltip's lines for an item, as the game would show them.
local function Tooltip(id)
  local tip = {}
  local fake = { AddDoubleLine = function(self, l, r) tip[#tip + 1] = l .. " | " .. r end,
                 AddLine = function(self, l) tip[#tip + 1] = l end,
                 GetItem = function() return "x", "|Hitem:" .. id .. "::|h[x]|h" end }
  GameTooltip.scripts.OnTooltipSetItem(fake)
  return tip
end

local function Visible()
  local all = {}
  for _, fs in ipairs(FONTSTRINGS) do if fs:IsVisible() and fs.text and fs.text ~= "" then all[#all + 1] = fs.text end end
  return all
end

-- The mailbox with auction house invoices: MAILS = { { name, bid, cut, n, daysLeft } }
MAILS_STUB = function()
  MAILS = {}
  function GetInboxNumItems() return #MAILS end
  function GetInboxInvoiceInfo(i) local m = MAILS[i] return "seller", m.name, nil, m.bid, m.bid, 0, m.cut, 0, 0, 0, m.n end
  function GetInboxHeaderInfo(i) local m = MAILS[i] return nil, nil, "Auction House", "x", m.bid - m.cut, 0, m.daysLeft end
  function GetInboxItem() return nil end
end

-- Seconds since 1970 of a UTC date and hour, by arithmetic (os.time would go through this machine's time zone).
local function UTC(y, mo, d, h)
  local yy = mo <= 2 and y - 1 or y
  local era = math.floor(yy / 400)
  local yoe = yy - era * 400
  local doy = math.floor((153 * (mo + (mo > 2 and -3 or 9)) + 2) / 5) + d - 1
  local doe = yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy
  return (era * 146097 + doe - 719468) * 86400 + (h or 0) * 3600
end

-- The player's clock: US Eastern (Ohio). EDT (UTC-4) from 2:00 on March 8 2026 (07:00 UTC) until 2:00 on November 1
-- 2026 (06:00 UTC), EST (UTC-5) outside that. date("!...") stays UTC, as in the game.
local SPRING, FALL = UTC(2026, 3, 8, 7), UTC(2026, 11, 1, 6)
local function EasternClock()
  function date(f, t)
    t = t or SERVER
    if f:sub(1, 1) == "!" then return os.date(f, t) end
    local off = (t >= SPRING and t < FALL) and -4 * 3600 or -5 * 3600
    return os.date("!" .. f, t + off)
  end
end

local tests = {}
local function Test(name, fn) tests[#tests + 1] = { name, fn } end

---------------------------------------------------------------------------------------------------------------------
-- 1. Your own messages coming back are taken for a guildmate's.
--
-- The server sends your own guild addon messages back to you; Sync.lua's IsMe is there to skip them. It compares
-- the sender, cut at the first hyphen, with UnitName("player"). On this client those two are not the same string:
-- UnitName("player") is the first name, and the channel's sender is the full name. The user's real saved data shows
-- it: his characters are saved under "Jesus" and "The" (DB.chars is keyed by MW.Me(), which is UnitName("player")),
-- his sales pairs are "Jesus@..." and "The@...", while guildmates' messages arrive from "Ms Tique" and "Based
-- Gaymer" (guildCrafters[...].by) whose own names for themselves are "Ms" and "Based"; and his saved log has
-- "crafters: Jesus Macy sent 0 character(s)" a second after each "sent who can make what" of his own.
--
-- Expected: with nobody else in the guild online, nobody is listed as sharing with you (/mw says "sharing with ...",
-- and a scan's 300 messages of prices go out only when someone is listed).
Test("own_messages_taken_for_a_guildmates", function()
  local MW = Fresh({ pre = function()
    function UnitName() return "Jesus" end
    function GetRealmName() return "" end
  end })
  ECHO = function(msg) C_Timer.After(0.05, function() FireEvent("CHAT_MSG_ADDON", "Marketwright1", msg, "GUILD", "Jesus Macy") end) end
  Advance(30)   -- the login hello goes out, and comes back
  return #MW.Sync.Peers() == 0
end)

---------------------------------------------------------------------------------------------------------------------
-- 2. The same cause, and what it costs: a guildmate who logs in while your prices are going out never gets them.
--
-- A set of prices takes minutes to send. Someone who says hello partway through missed the start, so Sync.lua sends
-- the whole set again once it's done ("again from the start once it's done"). But the last message of the first
-- send comes back to you, isn't recognised as your own (test 1), and is read as "a guildmate sent prices no older
-- than ours waiting to go: drop ours". The second send is dropped.
--
-- Expected: everything sent after Bob's hello contains one whole set of prices. (With UnitName("player") returning
-- the full name, as the harness has it, this passes: 417 messages go out instead of 210.)
Test("late_joiner_never_gets_the_prices", function()
  local MW = Fresh({ pre = function()
    function UnitName() return "Jesus" end
    function GetRealmName() return "" end
  end })
  ECHO = function(msg) C_Timer.After(0.05, function() FireEvent("CHAT_MSG_ADDON", "Marketwright1", msg, "GUILD", "Jesus Macy") end) end
  Advance(30)
  Recv("Ann Lee", 5, "h" .. MW.MarketKey() .. "\t0\t1\n")   -- Ann is on
  SENT = {}
  local rows = {}
  for i = 1, 3000 do rows[i] = { 1000 + i, 1, 100 + i, 4, "" } end
  Scan(MW, rows)       -- 207 messages of prices start going out
  Advance(40)
  local before = #SENT
  Recv("Bob Ray", 9, "H" .. MW.MarketKey() .. "\t0\t1\n")   -- Bob logs in: he has no prices
  Advance(900)
  local got, whole = {}, false
  for i = before + 1, #SENT do
    local id, k, total, part = SENT[i]:match("^(%d+):(%d+):(%d+):(.*)$")
    local g = got[id] or { n = 0, parts = {} }
    got[id] = g
    if not g.parts[k] then g.parts[k], g.n = part, g.n + 1 end
    if g.n == tonumber(total) and g.parts["1"]:sub(1, 1) == "S" then whole = true end
  end
  return whole
end)

---------------------------------------------------------------------------------------------------------------------
-- 3. Two sales of the same item, quantity and price within two hours count as one.
--
-- Inventory.lua names each sale's mail name|price|quantity|two-hour slot so a mail read twice counts once. Three
-- different mails that agree on those (three lots of 4 Sulfuric Acid at the same price, bought minutes apart: what
-- posting several identical lots gets you) get one name, and two of them are thrown away.
--
-- Expected: three invoices in the mailbox are three sales, 12 sold. /mw sales and the green bars read from this.
Test("identical_sales_counted_once", function()
  local MW = Fresh({ pre = MAILS_STUB })
  MAILS = {
    { name = "Sulfuric Acid", bid = 9512, cut = 475, n = 4, daysLeft = 29.990 },
    { name = "Sulfuric Acid", bid = 9512, cut = 475, n = 4, daysLeft = 29.985 },
    { name = "Sulfuric Acid", bid = 9512, cut = 475, n = 4, daysLeft = 29.980 },
  }
  FireEvent("MAIL_SHOW") FireEvent("MAIL_INBOX_UPDATE") FireEvent("MAIL_CLOSED")
  local w = MW.Charts.MyWeek()
  return w.n == 12 and w.net == 3 * (9512 - 475)
end)

---------------------------------------------------------------------------------------------------------------------
-- 4. The hello doesn't list sales pairs you were sent but had already counted the hours of.
--
-- A hello lists the pairs you have "so nobody sends them again" (Sync.lua, PairIds). A guildmate's pair whose hours
-- your own scans already cover is remembered only as a span (HasPair finds it) and not in m.pairs, which is all the
-- hello lists. So every time you log in, a guildmate sends it again (real pairs are 45 to 95 messages each), for the
-- week they keep it.
--
-- Expected: after Bob's pair has come in, your hello names it.
Test("hello_omits_pairs_already_covered", function()
  local MW = Fresh()
  local key = MW.MarketKey()
  Scan(MW, { { 2589, 20, 400, 4, "" }, { 2589, 20, 420, 4, "" } })
  local t1 = SERVER
  Jump(2 * 3600)
  Scan(MW, { { 2589, 20, 420, 4, "" } })
  local t2 = SERVER
  -- Bob scanned twice inside those two hours
  local bobId = "Bob@" .. (t2 - 300)
  Recv("Bob-Forever", 11, "P" .. table.concat({ key, bobId, t1 + 300, t2 - 300, "Bob", MW.I.SALES_V }, "\t") .. "\n2589:20")
  if not MW.I.HasPair(MW.Market(), bobId) then error("the pair wasn't taken at all") end
  Advance(100)
  SENT = {}
  Recv("Ann-Forever", 12, "H" .. key .. "\t0\t1\n")   -- Ann says hello: we answer with what we have
  Advance(30)
  for _, s in ipairs(SENT) do
    if s:match("^%d+:%d+:%d+:h") and s:find(bobId, 1, true) then return true end
  end
  return false
end)

---------------------------------------------------------------------------------------------------------------------
-- 5. A price that didn't move is shown as a range it never had.
--
-- The chart's legend ends with the prices' range ("12s to 13s"). When every point is the same price (one scan so
-- far, or an item that holds its price), SetLines widens its scale by a copper each way so it has something to
-- draw, and the legend prints the widened scale: an item at 100g all week reads "99g 99s to 100g".
--
-- Expected: the lowest price in the legend is the lowest price there was, 100g.
Test("flat_price_shown_as_a_range", function()
  local MW = Fresh()
  ITEMS[100] = { name = "Thing" }
  MW.NoteDaily("100,1000000,3,1000000", SERVER - 60)
  local m = MW.Market()
  m.items, m.scanAt = "100,1000000,3,1000000", SERVER - 60
  MW.Charts.Show(100, nil, "week")
  local said
  for _, t in ipairs(Visible()) do
    if t == "99g 99s" then return false end   -- the widened scale printed as a price
    if t:match("^The lowest is") then said = t == "The lowest is 100g." end
  end
  if said == nil then error("no price line") end
  return said
end)

---------------------------------------------------------------------------------------------------------------------
-- 6. The tooltip says "none in your scans" for an item your scans counted a sale of.
--
-- The tooltip rounds sales a day to a whole number and calls 0 "none in your scans". One sold in 60 hours of scans
-- is 0.4 a day: the chart's own line for the same item says "about 0.4 sell a day", the tooltip says none sold.
-- The slow sellers are the dear ones, where "does this sell at all" is the question.
--
-- Expected: with a sale counted, the tooltip doesn't say none.
Test("tooltip_says_none_sold_when_one_did", function()
  local MW = Fresh()
  local m = MW.Market()
  m.items, m.scanAt = "100,500000,3,500000", SERVER - 60
  local today = MW.Today()
  m.days[today] = { h = 20, s = { [100] = 1 } }
  m.days[today - 1] = { h = 20, s = {} }
  m.days[today - 2] = { h = 20, s = {} }
  for _, l in ipairs(Tooltip(100)) do
    if l:find("Sells", 1, true) then return not l:find("none in your scans", 1, true) end
  end
  return true
end)

---------------------------------------------------------------------------------------------------------------------
-- 7. The tooltip credits your own search to a guildmate.
--
-- When the latest full scan is a guildmate's, the tooltip's heading says "scanned 5 hours ago by Bob". Search the
-- item yourself and MW.Item answers from your search (newer), so the heading's time is your search's, and it still
-- ends "by Bob": "scanned just now by Bob", over a price Bob never saw.
--
-- Expected: a price from your own search isn't said to be Bob's.
Test("tooltip_credits_your_search_to_a_guildmate", function()
  local MW = Fresh()
  Recv("Bob-Forever", 7, "S" .. table.concat({ MW.MarketKey(), SERVER - 5 * 3600, 900, 2, "Bob" }, "\t") .. "\n2589,20,40,22\n2840,90,500,100")
  MW.NoteSearch(2589, { { price = 30, qty = 5 } })
  local tip = Tooltip(2589)
  for _, l in ipairs(tip) do
    if l:find("^Marketwright") then return not l:find("by Bob", 1, true) end
  end
  error("no tooltip")
end)

---------------------------------------------------------------------------------------------------------------------
-- 8. "Yours is newer, so prices stay from yours" when the prices are from another guildmate's scan.
--
-- The chat line for a guildmate's scan that's older than what you have always calls what you have "yours". With
-- three people sharing it often isn't: your prices are Bob's (5 hours old), Cy's 9-hour-old scan is passed on, and
-- the line says yours is newer. You never scanned.
--
-- Expected: the line doesn't call Bob's scan yours.
Test("yours_is_newer_when_it_is_bobs", function()
  local MW = Fresh()
  local function snap(from, by, at)
    Recv(from, 7, "S" .. table.concat({ MW.MarketKey(), at, 900, 2, by }, "\t") .. "\n2589,20,40,22\n2840,90,500,100")
  end
  snap("Bob-Forever", "Bob", SERVER - 5 * 3600)
  PRINTS = {}
  snap("Cy-Forever", "Cy", SERVER - 9 * 3600)
  for _, p in ipairs(PRINTS) do
    if p:find("Cy's scan", 1, true) then return not (p:find("Yours is newer", 1, true) or p:find("from yours", 1, true)) end
  end
  return true   -- saying nothing would be fine too
end)

---------------------------------------------------------------------------------------------------------------------
-- 9, 10. The 3-day chart's blocks on the two days a year the clock changes.
--
-- Charts.lua: "12 blocks of 6 hours, from 12a, 6a, 12p, 6p your time", and BlockStart's comment says it handles clock
-- changes. It takes the hour on the clock and subtracts that many hours of 3,600 seconds, which is wrong on the day
-- the clock moves:
--   November 1 2026 (back an hour), at 9:30 that morning: the blocks run ... Sat 6p, Sun 12a (1 hour long), Sun 1a,
--     Sun 6a. A block starts at 1a, and the three days are a block short at the far end.
--   March 8 2026 (ahead an hour), at 10:30 that morning: ... Sat 12p, Sat 6p (5 hours), Sat 11p, Sun 6a. No block
--     starts at midnight, so nothing under the chart says where Sunday starts.
--
-- Expected: every block starts at 12a, 6a, 12p or 6p on the player's clock.
local function BlocksOnTheClock(now)
  local MW = Fresh()
  EasternClock()
  SERVER = now
  local d = MW.Charts.Blocks(100)
  for _, b in ipairs(d.blocks) do
    if tonumber(date("%H", b.t)) % 6 ~= 0 or date("%M%S", b.t) ~= "0000" then return false end
  end
  return true
end
Test("blocks_when_the_clock_goes_back", function() return BlocksOnTheClock(FALL + 8 * 3600 + 1800) end)      -- Nov 1, 9:30 EST
Test("blocks_when_the_clock_goes_ahead", function() return BlocksOnTheClock(SPRING + 7 * 3600 + 1800) end)   -- Mar 8, 10:30 EDT

---------------------------------------------------------------------------------------------------------------------
-- 11. The week's days are UTC days, labelled as if they were yours.
--
-- The 3-day view is in "your local time"; the week view (and /mw sales) buckets by day number of server time, UTC,
-- and labels each with date("!%a"). For a player in Ohio the day turns over at 7 in the evening (8 in summer): a
-- sale that comes in at 8:30 on Friday evening is drawn in a bar labelled "Sat", and Friday's bar ends at 7pm.
--
-- Expected: the bar holding a sale made on your Friday evening is labelled Fri.
Test("friday_evening_sale_labelled_sat", function()
  local MW = Fresh({ pre = MAILS_STUB })
  EasternClock()
  SERVER = UTC(2026, 12, 5, 1) + 1800   -- Friday December 4 2026, 8:30pm Eastern
  if date("%a %H:%M") ~= "Fri 20:30" then error("the clock model is off: " .. date("%a %H:%M")) end
  MAILS = { { name = "Sulfuric Acid", bid = 9512, cut = 475, n = 4, daysLeft = 30 } }
  FireEvent("MAIL_SHOW") FireEvent("MAIL_INBOX_UPDATE") FireEvent("MAIL_CLOSED")
  MW.Charts.ShowMySales()
  local w = MW.Charts.MyWeek()
  local at
  for i, d in ipairs(w.days) do if d.n > 0 then at = i end end
  if not at then error("the sale isn't in the week") end
  local names = { Sun = true, Mon = true, Tue = true, Wed = true, Thu = true, Fri = true, Sat = true }
  local labels = {}
  for _, fs in ipairs(FONTSTRINGS) do if fs:IsVisible() and names[fs.text or ""] then labels[#labels + 1] = fs.text end end
  if #labels ~= 7 then error("expected 7 day labels, got " .. #labels) end
  return labels[at] == "Fri"
end)

---------------------------------------------------------------------------------------------------------------------
-- 12. The tooltip writes to the global variable "_".
--
-- TooltipLines (Marketwright.lua) has `usual, _, t = MW.History.Get(id)` with no local `_` in scope, so every
-- tooltip of an item that isn't listed now sets the global `_` from addon code. That's the classic way an addon
-- taints the game's own code: anything of Blizzard's that reads the global `_` afterwards runs tainted, and a
-- protected action from it is blocked ("interface action failed because of an AddOn").
--
-- Expected: showing a tooltip creates no global variables.
Test("tooltip_sets_global_underscore", function()
  local MW = Fresh()
  local m = MW.Market()
  m.items, m.scanAt = "100,50,3,60", SERVER - 60
  MW.History.Note(200, 500, 600, SERVER - 86400)   -- item 200: seen yesterday, not listed now
  _G._ = nil
  local leaked = {}
  setmetatable(_G, { __newindex = function(t, k, v) leaked[#leaked + 1] = tostring(k) rawset(t, k, v) end })
  local ok, err = pcall(Tooltip, 200)
  setmetatable(_G, nil)
  if not ok then error(err) end
  return #leaked == 0
end)

---------------------------------------------------------------------------------------------------------------------
-- 13. Hammerprice's newest scan, read for prices: an auction with no buyout prices the item at 0c.
--
-- Marketwright's own scan skips auctions with no buyout (bid only: buyout 0). The import of Hammerprice's saved
-- scan (ParseRows, then Snapshot) doesn't, so one bid-only auction makes the item's lowest and typical price 0:
-- the tooltip reads "Price 0c (40 listed)" over linen that's 21c each. Whether Hammerprice's export keeps bid-only
-- rows I couldn't check (the export isn't in the data I was given); its rows do carry a minBid column.
--
-- Expected: linen with one bid-only lot and one lot at 420c for 20 is 21c each, 20 listed with a buyout.
Test("import_prices_bid_only_auction_at_0c", function()
  local MW = Fresh()
  Hammerprice = { export = { scans = {
    { id = "h1", kind = "full", time = SERVER - 3600, faction = "Horde", realm = "Forever", encoding = "csv",
      data = "key,count,buyout,minBid,timeLeft\n2589,20,0,150,4\n2589,20,420,0,4" },
  } } }
  MW.ImportHammerprice()
  Advance(2)
  local low, listed = MW.Item(2589)
  return low == 21 and listed == 20
end)

---------------------------------------------------------------------------------------------------------------------
-- 14. A guild bank tab somebody emptied keeps its old contents.
--
-- ReadGuildBank records a tab when it has something in it or is the one on screen, because a tab the server hasn't
-- sent yet looks empty. But on opening the bank it asks the server for every tab (QueryTabs), and a tab that comes
-- back empty after being asked for is empty. It's still skipped: 40 bars taken out of tab 2 by a guildmate stay in
-- Inventory.GuildBank() (and go on to the guild) until someone clicks on that tab. A judgement call on how much
-- can be told from the events; the count is wrong either way.
--
-- Expected: after a visit in which tab 2 was asked for and came back empty, the bars are gone from the count.
Test("emptied_guild_bank_tab_keeps_its_items", function()
  local MW = Fresh({ pre = function()
    GB = { [1] = { [1] = { 2589, 20 } }, [2] = { [5] = { 2840, 40 } } }
    LOADED = { [1] = true }
    function GetGuildInfo() return "It Was Us" end
    function GetNumGuildBankTabs() return 2 end
    function GetGuildBankTabInfo(tab) return "Tab " .. tab, 1, true end
    function GetCurrentGuildBankTab() return 1 end
    function QueryGuildBankTab(tab) LOADED[tab] = true C_Timer.After(0.2, function() FireEvent("GUILDBANKBAGSLOTS_CHANGED") end) end
    function GetGuildBankItemLink(tab, slot) local e = LOADED[tab] and GB[tab][slot] return e and ("|Hitem:" .. e[1] .. "::|h") or nil end
    function GetGuildBankItemInfo(tab, slot) local e = LOADED[tab] and GB[tab][slot] return 1, e and e[2] or 0 end
  end })
  FireEvent("GUILDBANKFRAME_OPENED") Advance(2) FireEvent("GUILDBANKFRAME_CLOSED") Advance(1)
  if MW.Inventory.GuildBank()[2840] ~= 40 then error("the bars weren't read in the first place") end
  Jump(3600)
  GB[2] = {}                -- a guildmate took the bars
  LOADED = { [1] = true }   -- a new visit: the server has sent only the tab on screen so far
  FireEvent("GUILDBANKFRAME_OPENED") Advance(2) FireEvent("GUILDBANKFRAME_CLOSED") Advance(1)
  return (MW.Inventory.GuildBank()[2840] or 0) == 0
end)

---------------------------------------------------------------------------------------------------------------------

for _, t in ipairs(tests) do
  local ok, res = pcall(t[2])
  if getmetatable(_G) then setmetatable(_G, nil) end
  if not ok then
    write("FINDING " .. t[1] .. ": ERROR " .. tostring(res) .. "\n")
  else
    write("FINDING " .. t[1] .. ": " .. (res and "GREEN" or "RED") .. "\n")
  end
end
