-- Marketwright sales counting: tests that assert the right behavior and FAIL against the code as it stands.
-- Run: python3 /tmp/adv/run.py /tmp/adv/findings/test_findings.lua
-- One line per test: "FINDING <name>: RED" (fails, as expected today) or "GREEN" (passes).
-- Nothing in /tmp/adv/src or /tmp/adv/harness is changed; the fake client is loaded fresh for every test.

local FILES = { "Marketwright.lua", "Kit.lua", "AH.lua", "Inventory.lua", "Sync.lua", "Recipes.lua", "Crafters.lua", "History.lua", "Charts.lua", "Settings.lua" }
local H = 3600
local real_print = print
local out = {}

-- A fresh fake client and a fresh copy of the addon. db: what was saved before (MarketwrightDB), or nil.
-- opts.guild: in a guild, with the addon channel captured in SENT. opts.hammerprice: Hammerprice's global.
local function fresh(db, opts)
  opts = opts or {}
  dofile(TEST_ROOT .. "/stubs.lua")
  PRINTS = {}   -- the addon's chat lines: kept here, not printed
  print = function(...) local t = {} for i = 1, select("#", ...) do t[#t + 1] = tostring(select(i, ...)) end PRINTS[#PRINTS + 1] = table.concat(t, " ") end
  local after0 = C_Timer.After
  C_Timer.After = function(d, fn) return after0(d > 0 and d or 1 / 60, fn) end   -- a frame between "next frame" timers
  REPL, CALLS = {}, 0
  C_AuctionHouse = C_AuctionHouse or {}
  C_AuctionHouse.ReplicateItems = function() C_Timer.After(1, function() FireEvent("REPLICATE_ITEM_LIST_UPDATE") end) end
  C_AuctionHouse.GetNumReplicateItems = function() return #REPL end
  C_AuctionHouse.GetReplicateItemInfo = function(i)
    CALLS = CALLS + 1
    local r = REPL[i + 1]
    if not r then return nil end
    return "name", 1, r[2], 1, true, 1, 1, 0, 0, r[3], 0, false, nil, r[5], r[5], 0, r[1], true
  end
  C_AuctionHouse.GetReplicateItemTimeLeft = function(i) return REPL[i + 1] and REPL[i + 1][4] end
  C_ChatInfo = C_ChatInfo or {}
  C_ChatInfo.RegisterAddonMessagePrefix = function() return true end
  SENT = {}
  C_ChatInfo.SendAddonMessage = function(prefix, msg) SENT[#SENT + 1] = msg return 0 end
  local guild = opts.guild
  function IsInGuild() return guild end
  C_EncodingUtil = { CompressString = function(s) return s end, EncodeBase64 = function(s) return s end,
                     DecodeBase64 = function(s) return s end, DecompressString = function(s) return s end }
  MarketwrightDB = db
  Hammerprice = opts.hammerprice
  for _, f in ipairs(FILES) do assert(loadfile(MW_ROOT .. "/" .. f))("Marketwright", {}) end
  FireEvent("ADDON_LOADED", "Marketwright")
  FireEvent("PLAYER_LOGIN")
  Advance(0.1)
  return Marketwright
end
local function Jump(sec) SERVER = SERVER + sec NOW = NOW + sec end
-- One full scan through the real reading path: open the auction house, let the list come and be read, close.
local function Scan(list)
  MarketwrightDB.lastRequest = 0
  REPL = list
  FireEvent("AUCTION_HOUSE_SHOW") Advance(90)
  FireEvent("AUCTION_HOUSE_CLOSED") Advance(1)
end
-- What's counted as sold of an item today (units), whatever the hours.
local function Counted(MW, id)
  local n = 0
  for _, e in pairs(MW.Market().days) do n = n + (e.s and e.s[id] or 0) end
  return n
end
-- A guildmate's pair over the addon channel (v nil: sent by a copy from before the counting version).
local function SendPair(key, from, id, a, b, by, sold, v)
  local body = "P" .. table.concat({ key, id, a, b, by, v }, "\t") .. "\n" .. sold
  FireEvent("CHAT_MSG_ADDON", "Marketwright1", "9:1:1:" .. body, "GUILD", from)
end

local function finding(name, fn)
  local ok, pass, detail = pcall(fn)
  print = real_print
  local line
  if not ok then line = "FINDING " .. name .. ": RED (error: " .. tostring(pass) .. ")"
  else line = "FINDING " .. name .. ": " .. (pass and "GREEN" or "RED") .. (detail and ("  [" .. detail .. "]") or "") end
  out[#out + 1] = line
end

---------------------------------------------------------------------------------------------------------------------
-- 1. Two listings alike (same count, same buyout), one with under 2 hours left and one with over 12. Five hours on,
--    one of them is still up, and it shows over 12 hours left: it is the long one, and the short one ran out.
--    Nothing was bought, so nothing should count (rule 2: only units that couldn't have run out). And whatever the
--    answer is, it must not depend on the order the server happened to list the two rows in.
--    Today: short row first -> 20 sold; long row first -> none. Same listings, two answers.
finding("twins_short_and_long_depend_on_row_order", function()
  local MW = fresh()
  local Sold = MW.SoldBetween
  local a = Sold({ [2589] = { 20, 2000, 2, "", 20, 2000, 4, "" } }, { [2589] = { 20, 2000, 4, "" } }, 5 * H, 4, false)[2589]
  local b = Sold({ [2589] = { 20, 2000, 4, "", 20, 2000, 2, "" } }, { [2589] = { 20, 2000, 4, "" } }, 5 * H, 4, false)[2589]
  return a == nil and b == nil, "short row first: " .. tostring(a) .. ", long row first: " .. tostring(b) .. "; want nil both"
end)

-- 1a. The other way round: the same two twins, one hour on, and the one still up shows under 30 minutes left. A
--    listing that had over 12 hours left can't be down to 30 minutes an hour later, so the one still up is the
--    short one and the long one is gone. It couldn't have run out: it was bought, 20 sold, whatever the row order.
--    Today: long row first -> none (the sale is missed); short row first -> 20.
finding("twins_a_real_sale_missed_by_row_order", function()
  local MW = fresh()
  local Sold = MW.SoldBetween
  local a = Sold({ [2589] = { 20, 2000, 4, "", 20, 2000, 2, "" } }, { [2589] = { 20, 2000, 1, "" } }, 1 * H, 4, false)[2589]
  local b = Sold({ [2589] = { 20, 2000, 2, "", 20, 2000, 4, "" } }, { [2589] = { 20, 2000, 1, "" } }, 1 * H, 4, false)[2589]
  return a == 20 and b == 20, "long row first: " .. tostring(a) .. ", short row first: " .. tostring(b) .. "; want 20 both"
end)

-- 1b. The same through two whole scans (the real reading path): a short listing runs out, nothing is bought.
finding("a_short_twin_running_out_counts_as_a_sale", function()
  local MW = fresh()
  Scan({ { 2589, 20, 2000, 2, "" }, { 2589, 20, 2000, 4, "" }, { 4306, 1, 500, 4, "" } })
  Jump(5 * H)
  Scan({ { 2589, 20, 2000, 4, "" }, { 4306, 1, 500, 4, "" } })
  local n = Counted(MW, 2589)
  return n == 0, "linen counted sold: " .. n .. "; want 0"
end)

---------------------------------------------------------------------------------------------------------------------
-- 2. Bob (on 0.6) counted a pair, Bob@5, the new way. Dan is still on the older Marketwright: it keeps Bob's pair
--    and passes it on without the counting version (the older copy doesn't know the 6th field). We hear Dan's copy
--    first, skip it and remember the id. Then Bob's own copy of the same pair arrives, marked "2". It is a good
--    count and should be added. Today it's dropped, because the id sits in skipPairs; and since our hello lists
--    skipped ids as had, nobody ever sends it again.
finding("a_good_pair_first_heard_through_an_older_copy_is_lost", function()
  local key = "Forever-Horde"
  local MW = fresh(nil, { guild = true })
  local m = MW.Market()
  local a, b = SERVER - 5000, SERVER - 3000
  SendPair(key, "Dan-Forever", "Bob@5", a, b, "Bob-Forever", "8068:91", nil)   -- passed on by the older copy
  SendPair(key, "Bob-Forever", "Bob@5", a, b, "Bob-Forever", "8068:91", "3")   -- Bob own, current way
  local n = Counted(MW, 8068)
  return n == 91, "counted " .. n .. " of Bob's 91; want 91"
end)

---------------------------------------------------------------------------------------------------------------------
-- 3. The one-time reset drops every sale counted before 0.6, with the reason that the scans they came from aren't
--    kept. That isn't so for the pairs read from Hammerprice's saved scans: Hammerprice still has them. But the
--    reset leaves DB.imported as it was, so those pairs are never read again and their hours stay empty.
--    Right: after the reset, Hammerprice's scans still on hand are counted again the new way (here: 91 of a lot of
--    6,000 shot bought between two of its scans, 1.5 hours apart -> 91 sold; scans counted at most 2 hours apart).
finding("reset_drops_hammerprice_sales_for_good", function()
  dofile(TEST_ROOT .. "/stubs.lua")
  local t1, t2 = SERVER - 5.5 * H, SERVER - 4 * H
  local hp = { export = { scans = {
    { id = "h1", kind = "full", time = t1, faction = "Horde", realm = "Forever", encoding = "csv",
      data = "key,count,buyout,minBid,timeLeft\n8068,6000,18000,0,4" },
    { id = "h2", kind = "full", time = t2, faction = "Horde", realm = "Forever", encoding = "csv",
      data = "key,count,buyout,minBid,timeLeft\n8068,5909,17727,0,4" },
  } } }
  -- as 0.5 left it: the pair read once (the old way: all 6,000 counted), no salesV
  local db = { imported = { ["h1>h2"] = true }, markets = { ["Forever-Horde"] = {
    days = { [math.floor(t2 / 86400)] = { h = 1.5, s = { [8068] = 6000 } } },
    spans = { { t1, t2, "hp:h1>h2" } }, pairs = { ["hp:h1>h2"] = { a = t1, b = t2, enc = "csv", data = "8068:6000" } },
    items = "8068,3,5909,3", scanAt = t2, scans = {}, searched = {}, hist = {} } } }
  local MW = fresh(db, { hammerprice = hp })
  Advance(40)   -- the import runs 20 seconds after login
  local n = Counted(MW, 8068)
  local _, hours = MW.SoldPerDay(8068)
  return n == 91, "after the reset: " .. n .. " sold over " .. tostring(hours) .. " hours; want 91 over 1.5"
end)

---------------------------------------------------------------------------------------------------------------------
-- 4. The first scan names its sellers, the next one doesn't (names not loaded, or the server stopped sending them).
--    Every listing is still up, untouched: nothing was bought. Right: none sold. A listing with no name on it now
--    can't be told apart from the same count and buyout under a name before, and "can't tell" isn't a sale.
--    Today every listing that couldn't have run out counts as sold, all of it.
finding("names_in_one_scan_and_not_the_next_count_everything_sold", function()
  local MW = fresh()
  Scan({ { 8068, 6000, 18000, 4, "Ann" }, { 2589, 20, 2000, 4, "Bob" }, { 4306, 1, 500, 4, "Cid" } })
  Jump(1 * H)
  Scan({ { 8068, 6000, 18000, 4, "" }, { 2589, 20, 2000, 4, "" }, { 4306, 1, 500, 4, "" } })
  local shot, linen = Counted(MW, 8068), Counted(MW, 2589)
  return shot == 0 and linen == 0, "shot " .. shot .. ", linen " .. linen .. "; want 0, 0"
end)

---------------------------------------------------------------------------------------------------------------------
-- 5. One row of a scan comes back with no time left (nil: the client couldn't say). The reader turns that into 0,
--    takes the whole scan for a 0-3 client, and from then on treats "long" (3: 2 to 12 hours left) as "very long".
--    Here a listing with 2 to 12 hours left is gone 10 hours later. It could have run out, so it must not count.
--    The scan itself shows the scale: it has a 4 in it, so it's a 1-4 client.
finding("one_row_without_time_left_makes_long_listings_count", function()
  local MW = fresh()
  Scan({ { 2589, 20, 2000, 3, "" }, { 4306, 1, 500, 4, "" }, { 7777, 1, 900, nil, "" } })
  Jump(10 * H)
  Scan({ { 4306, 1, 500, 4, "" } })
  local n = Counted(MW, 2589)
  return n == 0, "linen with 2-12 hours left, gone after 10: counted " .. n .. "; want 0"
end)

---------------------------------------------------------------------------------------------------------------------
-- 6. Closing the auction house while the last rows are being read, when the client has already let the list go.
--    The reader checks for that every 400 rows, but not after the rows past the last multiple of 400. With 3,999
--    rows the last 399 come back empty, that's under a tenth, and the scan is kept without them. Against the scan
--    before, those 399 listings are "gone" and counted as sold. Nothing was bought.
--    Right: a scan with rows it couldn't read isn't proof that anything sold (the scan is dropped, as it is when
--    this happens earlier in the read, or at least those rows aren't counted).
finding("closing_during_the_last_rows_counts_them_as_sold", function()
  local MW = fresh()
  local list = {}
  for i = 1, 3999 do list[i] = { 100000 + i, 1, 500, 4, "" } end
  Scan(list)
  Jump(1 * H)
  MarketwrightDB.lastRequest = 0
  REPL, CALLS = list, 0
  FireEvent("AUCTION_HOUSE_SHOW")
  local guard = 0
  while CALLS < 3600 and guard < 20000 do Advance(1 / 120) guard = guard + 1 end   -- read up to row 3,600
  local read = CALLS
  REPL = {}                                  -- the client lets the list go
  FireEvent("AUCTION_HOUSE_CLOSED") Advance(5)
  local sold = 0
  for _, e in pairs(MW.Market().days) do for _, n in pairs(e.s or {}) do sold = sold + n end end
  return sold == 0, "rows read before closing: " .. read .. " of 3999; units counted sold: " .. sold .. "; want 0"
end)

---------------------------------------------------------------------------------------------------------------------
-- 7. A listing with no buyout (bid only) can't be bought between two scans: with over 12 hours left it can only
--    have been taken down. Marketwright's own scans leave such rows out, but a scan saved by Hammerprice is read as
--    it is, and its rows carry a buyout of 0. Right: a bid-only listing gone is not a sale.
finding("bid_only_listing_gone_counts_as_sold", function()
  dofile(TEST_ROOT .. "/stubs.lua")
  local hp = { export = { scans = {
    { id = "h1", kind = "full", time = SERVER - 8 * H, faction = "Horde", realm = "Forever", encoding = "csv",
      data = "key,count,buyout,minBid,timeLeft\n9999,1,0,45000,4\n4306,1,500,400,4" },
    { id = "h2", kind = "full", time = SERVER - 4 * H, faction = "Horde", realm = "Forever", encoding = "csv",
      data = "key,count,buyout,minBid,timeLeft\n4306,1,500,400,4" },
  } } }
  local MW = fresh(nil, { hammerprice = hp })
  Advance(40)
  local n = Counted(MW, 9999)
  return n == 0, "bid-only breastplate counted sold: " .. n .. "; want 0"
end)

---------------------------------------------------------------------------------------------------------------------
-- 8. A first install: nothing saved, so nothing to reset. The reset's guard treats "no salesV" as "counted the old
--    way" even when there are no sales at all, and tells a new user their sales counts were reset.
--    Right: with no sales saved, say nothing (mark the version quietly).
finding("first_install_is_told_its_sales_were_reset", function()
  local MW = fresh(nil)
  Advance(20)
  local said = false
  for _, p in ipairs(PRINTS) do if p:find("sales counts were reset", 1, true) then said = true end end
  return not said, "a first install is told 'sales counts were reset': " .. tostring(said) .. "; want false"
end)

for _, l in ipairs(out) do real_print(l) end
print("MW ADV SALES DONE")
