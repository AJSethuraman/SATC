-- Marketwright on its own: scans, prices, sales, relists, cooldown, a closed auction house, importing Hammerprice's scans
dofile(TEST_ROOT .. "/stubs.lua")
-- a frame between "next frame" timers, as in the game
local after0 = C_Timer.After
C_Timer.After = function(d, fn) return after0(d > 0 and d or 1 / 60, fn) end
local failures = 0
local function check(cond, msg) if not cond then failures = failures + 1 print("FAIL: " .. msg) end end
local function Jump(sec) SERVER = SERVER + sec NOW = NOW + sec end

-- the replicate list: { { itemID, count, buyout, timeLeft, owner } }
REPL = {}
REQUESTS = 0
C_AuctionHouse = C_AuctionHouse or {}
C_AuctionHouse.ReplicateItems = function() REQUESTS = REQUESTS + 1 C_Timer.After(1, function() FireEvent("REPLICATE_ITEM_LIST_UPDATE") end) end
C_AuctionHouse.GetNumReplicateItems = function() return #REPL end
C_AuctionHouse.GetReplicateItemInfo = function(i)
  local r = REPL[i + 1]
  if not r then return nil end
  return "name", 1, r[2], 1, true, 1, 1, 0, 0, r[3], 0, false, nil, r[5], r[5], 0, r[1], true
end
C_AuctionHouse.GetReplicateItemTimeLeft = function(i) return REPL[i + 1][4] end

C_ChatInfo = C_ChatInfo or {}
C_ChatInfo.RegisterAddonMessagePrefix = C_ChatInfo.RegisterAddonMessagePrefix or function() return true end
SENT = {}
C_ChatInfo.SendAddonMessage = function(prefix, msg, channel) SENT[#SENT + 1] = { prefix, msg, channel } return 0 end
function IsInGuild() return IN_GUILD end
for _, f in ipairs({ "Marketwright.lua", "Kit.lua", "AH.lua", "Inventory.lua", "Sync.lua", "Recipes.lua", "Crafters.lua", "History.lua", "Settings.lua" }) do
  assert(loadfile(MW_ROOT .. "/" .. f))("Marketwright", {})
end
local MW = Marketwright
FireEvent("ADDON_LOADED", "Marketwright")
FireEvent("PLAYER_LOGIN")
Advance(0.1)

-- 1. first scan, on opening the auction house
REPL = {
  { 2589, 20, 400, 4, "Ann" }, { 2589, 20, 420, 4, "Bob" }, { 2589, 5, 150, 4, "Cid" },
  { 9999, 1, 50000, 4, "Ann" }, { 9999, 1, 51000, 4, "Bob" }, { 9999, 1, 52000, 2, "Cid" },
  { 4306, 10, 2000, 4, "Dee" },
}
FireEvent("AUCTION_HOUSE_SHOW")
Advance(5)
check(REQUESTS == 1, "asked for a full scan on opening (got " .. REQUESTS .. ")")
local low, listed, value, at = MW.Item(2589)
check(low == 20 and listed == 45, "linen: lowest 20c each, 45 listed (got " .. tostring(low) .. ", " .. tostring(listed) .. ")")
check(value and value >= 20 and value <= 30, "market value from the cheapest 15% (got " .. tostring(value) .. ")")
local l2, q2 = MW.Item(1234)
check(l2 == nil and q2 == 0, "an item not listed: none")
check(MW.SoldPerDay(9999) == nil, "no sales from one scan")
FireEvent("AUCTION_HOUSE_CLOSED")

-- 2. too soon: no second scan asked for
Jump(600)
FireEvent("AUCTION_HOUSE_SHOW") Advance(5)
check(REQUESTS == 1, "under 15 minutes: no scan asked for")
FireEvent("AUCTION_HOUSE_CLOSED")

-- 3. an hour on: some bought, one relisted cheaper by its seller, one short one ran out
Jump(3600)
REPL = {
  { 2589, 20, 420, 4, "Bob" },                 -- Ann's 20 linen bought
  { 2589, 5, 140, 4, "Cid" },                  -- Cid cancelled and listed again cheaper: not a sale
  { 9999, 1, 51000, 3, "Bob" },                -- Ann's breastplate bought; Cid's (2 hours left) ran out or sold: not counted
  { 4306, 10, 2000, 3, "Dee" },                -- still there
  { 7777, 1, 9000, 4, "Eve" },                 -- new
}
FireEvent("AUCTION_HOUSE_SHOW")
Advance(5)
check(REQUESTS == 2, "second scan asked for")
local perDay, hours = MW.SoldPerDay(2589)
local gapH = 1 + 600 / 3600   -- the scan before was an hour and 10 minutes earlier
check(perDay and math.abs(perDay - 20 / gapH * 24) < 0.01, "linen: 20 sold (got " .. tostring(perDay) .. ")")
check(hours and math.abs(hours - gapH) < 0.01, "from an hour and 10 minutes of scans (got " .. tostring(hours) .. ")")
check(math.abs((MW.SoldPerDay(9999) or 0) - 1 / gapH * 24) < 0.01, "breastplate: 1 sold, Cid's short one not counted")
check(MW.SoldPerDay(4306) == 0, "silk still listed: none sold")
local l7, q7 = MW.Item(7777)
check(l7 == 9000 and q7 == 1, "new listing priced")
local _, q9 = MW.Item(2589)
check(q9 == 25, "linen now 25 listed (got " .. tostring(q9) .. ")")
FireEvent("AUCTION_HOUSE_CLOSED")

-- 4. closing the auction house while it's being read, and the client lets the list go: nothing saved, says so
Jump(3600)
local before = MW.Status()
REPL = {}
for i = 1, 30000 do REPL[i] = { 2589, 1, 100 + i, 4, "Zed" } end
FireEvent("AUCTION_HOUSE_SHOW")
Advance(3.6)   -- the list arrives at 4 s
Advance(1)     -- being read
REPL = {}
FireEvent("AUCTION_HOUSE_CLOSED")
Advance(2)
check(MW.Status() == before, "closed mid-read: the last scan stays the latest")
local said = false
for _, p in ipairs(PRINTS) do if p:find("closed before the scan was read") then said = true end end
check(said, "told you to stay a few seconds")

-- 5. a list another addon asked for counts too, and the same time is never counted twice
Jump(2 * 3600)
REPL = { { 2589, 20, 420, 4, "Bob" }, { 4306, 10, 2000, 3, "Dee" } }
FireEvent("AUCTION_HOUSE_SHOW")
FireEvent("REPLICATE_ITEM_LIST_UPDATE")    -- someone else's scan, before ours would go out
Advance(5)
check(REQUESTS == 3, "didn't ask again while another addon's list was being read (got " .. REQUESTS .. ")")
local _, h2 = MW.SoldPerDay(2589)
print("   hours after the 3rd scan: " .. tostring(h2))
FireEvent("AUCTION_HOUSE_CLOSED")

-- 6. Hammerprice's saved scans are never read: no price or sale comes from it (the owner, 7 Dec 2026: "Yes, remove it")
Jump(1800)
local pdBefore, pd9999 = MW.SoldPerDay(2589), MW.SoldPerDay(9999)
local lowBefore, qBefore = MW.Item(2589)
Hammerprice = { export = { scans = {
  { id = "h1", kind = "full", time = SERVER - 2.5 * 3600, faction = "Horde", realm = "Forever", encoding = "csv",
    data = "key,count,buyout,minBid,timeLeft\n2589,20,400,0,4\n2589,20,420,0,4\n9999,1,50000,0,4" },
  { id = "h2", kind = "full", time = SERVER - 60, faction = "Horde", realm = "Forever", encoding = "csv",
    data = "key,count,buyout,minBid,timeLeft\n2589,20,99,0,3" },
} }, Sources = { Get = function() return 777 end } }
check(MW.ImportHammerprice == nil, "no import of Hammerprice's scans")
FireEvent("PLAYER_LOGIN") Advance(30)
check(MW.SoldPerDay(2589) == pdBefore and MW.SoldPerDay(9999) == pd9999, "no sales from its scans")
local lowAfter, qAfter = MW.Item(2589)
check(lowAfter == lowBefore and qAfter == qBefore, "and no prices from its newest (got " .. tostring(lowAfter) .. ")")
REPL = { { 2589, 20, 420, 4, "Bob" } }
FireEvent("AUCTION_HOUSE_SHOW") Advance(5)
FireEvent("AUCTION_HOUSE_CLOSED")

-- 7. tooltip line and /mw
local tip = {}
local fakeTip = { AddDoubleLine = function(self, l, r) tip[#tip + 1] = l .. " | " .. r end,
                  AddLine = function(self, l) tip[#tip + 1] = l end,
                  GetItem = function() return "Linen Cloth", "|cffffffff|Hitem:2589::::::::20:::::|h[Linen Cloth]|h|r" end }
local hook = GameTooltip.scripts and GameTooltip.scripts.OnTooltipSetItem
check(hook ~= nil, "hooked item tooltips")
-- an item no scan has seen: no price from Hammerprice's 14-day value (its stand-in says 7s 77c for everything)
do
  local hp = {}
  local t2 = { AddDoubleLine = function(self, l, r) hp[#hp + 1] = l .. " | " .. r end, AddLine = function(self, l) hp[#hp + 1] = l end,
               GetItem = function() return "Unseen", "|Hitem:8888::|h[Unseen]|h" end }
  if hook then hook(t2) end
  check(not table.concat(hp, "/"):find("7s 77c"), "no price from Hammerprice in the tooltip (got " .. table.concat(hp, " / ") .. ")")
end
if hook then hook(fakeTip) end
for _, l in ipairs(tip) do print("   tooltip: " .. l) end
check(tip[2] and tip[2]:find("^Marketwright | scanned"), "tooltip heading (got " .. tostring(tip[2]) .. ")")
-- colour codes taken out: the coins' and the grey side note's
local function plain(s) return s and (s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
check(plain(tip[3]) == "  Price | 21c  (20 listed)", "price (got " .. tostring(tip[3]) .. ")")
check(tip[3]:find("21|cffeda55fc|r", 1, true) and tip[3]:find("|cff9a9a9e(20 listed)|r", 1, true), "the c in copper's colour, the note grey")
local sells
for _, l in ipairs(tip) do if l:find("^  Sells | about %d+ a day$") then sells = true end end
check(sells, "sells (got " .. table.concat(tip, " / ") .. ")")
for _, l in ipairs(tip) do check(not l:find("Watched", 1, true), "no Watched line") end
-- one cheap listing well under the rest: the typical price, and the lowest beside it
MW.NoteSearch(5555, { { price = 10, qty = 1 }, { price = 100, qty = 50 } })
tip = {}
fakeTip.GetItem = function() return "Bait", "|Hitem:5555::|h[Bait]|h" end
hook(fakeTip)
check(plain(tip[3]) == "  Price | 1s  (51 listed, lowest 10c)", "typical with the lowest beside it (got " .. tostring(tip[3]) .. ")")
-- rows another add-on adds (Craftwright's craft cost): last, under ours; and alone for an item no scan has seen
MW.OnTip(function(id) if id == 5555 or id == 7777 then return { { "Craft", "3c in materials", "good" } } end end)
MW.OnTip(function() error("a broken one shows nothing and stops nothing") end)
tip = {}
hook(fakeTip)
check(tip[#tip] == "  Craft | 3c in materials" and tip[3]:find("^  Price"), "another add-on's row, last (got " .. table.concat(tip, " / ") .. ")")
tip = {}
fakeTip.GetItem = function() return "Never Seen", "|Hitem:7777::|h[Never Seen]|h" end
hook(fakeTip)
check(tip[#tip] == "  Craft | 3c in materials", "none listed: the row still comes last (got " .. table.concat(tip, " / ") .. ")")
MarketwrightDB.tooltip = false
tip = {}
fakeTip.GetItem = function() return "Never Seen", "|Hitem:7777::|h[Never Seen]|h" end
hook(fakeTip)
check(#tip == 0, "tooltip lines off: none of them")
MarketwrightDB.tooltip = true
fakeTip.GetItem = function() return "Bait", "|Hitem:5555::|h[Bait]|h" end
-- the Forge's answer (MarketwrightBrain): what weeks of sweeps and searches say, one fact a line
MW.Brain = { markets = { [MW.MarketKey()] = { [2589] = { sold = 412.4, days = 9, hrs = 31.5, est = 0.6, reups = 11, takedowns = 1 }, [5555] = { sold = 0.3, days = 1, hrs = 2 },
                                              [5557] = { sold = 812.1, days = 3, hrs = 13.8, hrs_srch = 7.2 }, [5558] = { sold = 40, days = 3, hrs = 12.4, hrs_srch = 0.4 } },
                         ["Elsewhere-Alliance"] = { [5556] = { sold = 9, days = 2 } } } }
tip = {}
fakeTip.GetItem = function() return "Linen Cloth", "|Hitem:2589::|h[Linen Cloth]|h" end
hook(fakeTip)
local function line(t) for _, l in ipairs(tip) do if l == t then return true end end return false end
-- the Forge's figure is the "Sells" line now (MW.SoldPerDay), how long it watched under it
check(line("  Sells | about 412 a day"), "the Forge's count (got " .. table.concat(tip, " / ") .. ")")
for _, l in ipairs(tip) do check(not l:find("Watched", 1, true), "the hours watched: not said (the owner: \"no need to list watched there\")") end
check(line("  Re-posted | 11 times") and line("  Taken down | 1 time"), "re-posted and taken down")
-- hours of it your searches looked through: said from half an hour up
tip = {}
fakeTip.GetItem = function() return "Thick Spider's Silk", "|Hitem:5557::|h[Thick Spider's Silk]|h" end
hook(fakeTip)
check(line("  Sells | about 812 a day"), "searched: the sales (got " .. table.concat(tip, " / ") .. ")")
tip = {}
fakeTip.GetItem = function() return "Bait", "|Hitem:5555::|h[Bait]|h" end
hook(fakeTip)
check(line("  Sells | about 0.3 a day") and not line("  Re-posted | 0 times"), "a little, a day: no lines for none (got " .. table.concat(tip, " / ") .. ")")
MW.Brain = { markets = { [MW.MarketKey()] = { [5555] = { sold = 5, days = 0 } } } }
tip = {}
hook(fakeTip)
for _, l in ipairs(tip) do check(not l:find("^  Sells | about"), "no days behind it: no figure") end
-- six minutes of watching scaled to a day is noise: no sales line, but the counts still show
MW.Brain = { markets = { [MW.MarketKey()] = { [5555] = { sold = 12755.4, days = 1, hrs = 0.1, reups = 2 } } } }
tip = {}
hook(fakeTip)
for _, l in ipairs(tip) do check(not l:find("^  Sells | about"), "minutes watched: no sales a day (got " .. l .. ")") end
check(line("  Sells | watched 0.1 hours so far"), "minutes watched: says so (got " .. table.concat(tip, " / ") .. ")")
check(line("  Re-posted | 2 times"), "minutes watched: the re-posts still show")
-- another market's figures: not this one's
MW.Brain = { markets = { ["Elsewhere-Alliance"] = { [5555] = { sold = 9, days = 2 } } } }
tip = {}
hook(fakeTip)
for _, l in ipairs(tip) do check(not l:find("^  Sells | about 9"), "another market's count: not shown here") end
MW.Brain = nil
-- the typical price isn't pulled up by listings parked high
MW.NoteSearch(5556, { { price = 100, qty = 40 }, { price = 110, qty = 20 }, { price = 99999, qty = 200 } })
local _, _, typ = MW.Item(5556)
check(typ == 100, "parked listings don't pull the typical price up (got " .. tostring(typ) .. ")")
-- Hammerprice's tooltip: off while Marketwright's is on, back before the game saves
Hammerprice.db = { settings = { tooltip = { enabled = true } } }
FireEvent("PLAYER_LOGIN") Advance(3)
check(Hammerprice.db.settings.tooltip.enabled == false, "Hammerprice's tooltip off")
SlashCmdList.MARKETWRIGHT("hp")
check(Hammerprice.db.settings.tooltip.enabled == true, "/mw hp keeps both")
SlashCmdList.MARKETWRIGHT("hp")
check(Hammerprice.db.settings.tooltip.enabled == false, "/mw hp again: just ours")
FireEvent("PLAYER_LOGOUT")
check(Hammerprice.db.settings.tooltip.enabled == true, "its own setting as it was when the game saves")
SlashCmdList.MARKETWRIGHT("status")
local status = PRINTS[#PRINTS - 2] or ""
check(status:find("last scan") and status:find("auctions"), "/mw says the last scan (got " .. status .. ")")

-- 8. days older than 30 are dropped
local m = MW.Market()
m.days[math.floor(SERVER / 86400) - 40] = { h = 5, s = { [2589] = 99 } }
REPL = { { 2589, 20, 420, 4, "Bob" } }
Jump(3600)
FireEvent("AUCTION_HOUSE_SHOW") Advance(5)
check(m.days[math.floor(SERVER / 86400) - 40] == nil, "a day 40 days back dropped")

-- 9. closing while it's being read, and the client still has the list: the rest is read at once, the scan saved
Jump(3600)
REPL = {}
for i = 1, 3000 do REPL[i] = { 7070, 1, 100 + i, 4, "Zed" } end
FireEvent("AUCTION_HOUSE_SHOW")
Advance(4.2)   -- the list came: closed before reading starts
local reading = MW.Status()
FireEvent("AUCTION_HOUSE_CLOSED")
local _, q70 = MW.Item(7070)
Advance(1)
local _, q71 = MW.Item(7070)
check((q70 == 3000 or q71 == 3000), "closed mid-read, list still there: all 3000 read (got " .. tostring(q70) .. "/" .. tostring(q71) .. ")")
check(MW.Status() > reading, "and it's the latest scan")
Jump(3600)
REPL = {}
for i = 1, 30000 do REPL[i] = { 7071, 1, 100 + i, 4, "Zed" } end
FireEvent("AUCTION_HOUSE_SHOW")
Advance(4.8)   -- reading
local _, mid = MW.Item(7071)
FireEvent("AUCTION_HOUSE_CLOSED")
Advance(1)
local _, q72 = MW.Item(7071)
check((mid or 0) == 0 and q72 == 30000, "closed partway through reading: the rest read, all 30000 (got " .. tostring(mid) .. " then " .. tostring(q72) .. ")")

-- what was printed, as it stood (a FAIL printed here adds to PRINTS), less the /mw errors command's own name in the help
local printed = {}
for i, p in ipairs(PRINTS) do printed[i] = p end
for _, p in ipairs(printed) do if (p:gsub("/mw errors", "")):find("error") then failures = failures + 1 print("PRINT: " .. p) end end
for _, l in ipairs(MarketwrightDB.log or {}) do if l:find("error") then failures = failures + 1 print("LOG: " .. l) end end
print(failures == 0 and "MW OK" or (failures .. " MW FAILURES"))
