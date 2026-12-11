-- Marketwright's price history: a time ahead of the clock never shuts out this copy's own looks (Auctionator's
-- midday stamp, a guildmate's bad time), a guildmate's older usual price doesn't replace a fresh one, the day count
-- from a guildmate is capped, History.Get takes an id as text, and an import stays in the auction house it began in.
dofile(TEST_ROOT .. "/stubs.lua")
local after0 = C_Timer.After
C_Timer.After = function(d, fn) return after0(d > 0 and d or 1 / 60, fn) end
local failures = 0
local function check(cond, msg) if not cond then failures = failures + 1 print("FAIL: " .. msg) end end

C_ChatInfo = C_ChatInfo or {}
C_ChatInfo.RegisterAddonMessagePrefix = function() return true end
C_ChatInfo.SendAddonMessage = function() return 0 end
function IsInGuild() return false end
Hammerprice = nil
for _, f in ipairs({ "Marketwright.lua", "Kit.lua", "AH.lua", "Inventory.lua", "Sync.lua", "Recipes.lua", "Crafters.lua" }) do
  assert(loadfile(MW_ROOT .. "/" .. f))("Marketwright", {})
end
local MW = Marketwright
-- the guild message handler History registers
local Got
local register0 = MW.Sync.Register
MW.Sync.Register = function(kind, fn) if kind == "R" then Got = fn end return register0(kind, fn) end
assert(loadfile(MW_ROOT .. "/History.lua"))("Marketwright", {})
FireEvent("ADDON_LOADED", "Marketwright")
FireEvent("PLAYER_LOGIN")
Advance(1)
local H, I = MW.History, MW.I
check(Got, "the guild handler was registered")
local function hist() return I.Market().hist end
local function guild(line) Got("Mate", MW.MarketKey() .. "\t1\n" .. line) end

-- 1. Auctionator's newest day, begun 2 hours ago: its midday is 10 hours ahead of the clock
local now = I.Now()
local RAW = 2000
local DAY0 = now - RAW * 86400 - 7200
local list = { ["111"] = { { rawDay = tostring(RAW), minSeen = 500 }, { rawDay = tostring(RAW - 1), minSeen = 520 } },
               ["112"] = { { rawDay = tostring(RAW), minSeen = 700 } },
               ["113"] = { { rawDay = tostring(RAW - 1), minSeen = 900 } } }
Auctionator = { Constants = { SCAN_DAY_0 = DAY0 },
                Database = { db = { ["111"] = "x", ["112"] = "x", ["113"] = "x" },
                             GetPriceHistory = function(self, key) return list[key] or {} end } }
H.Note(111, 450, 450, now - 3600)    -- this copy saw it an hour ago, after Auctionator's day began
H.Note(112, 650, 650, now - 3 * 3600) -- and this one before it began
local function import()
  local done
  H.Import(function(ok, got) done = got end)
  for _ = 1, 400 do Advance(0.05) if done then break end end
  return done
end
local done = import()
check(done and done.auctionator >= 1, "import ran")
now = I.Now()
local _, low, t = H.Get(111)
check(low == 450, "our look an hour ago is newer than Auctionator's day: last lowest stays 4s 50c (got " .. tostring(low) .. ")")
check(t and t <= now, "111: no time ahead of the clock (got +" .. tostring(t and t - now) .. "s)")
_, low, t = H.Get(112)
check(low == 700 and t and t <= now, "an item last seen before Auctionator's day began: Auctionator's, not ahead of the clock (got "
  .. tostring(low) .. ", +" .. tostring(t and t - now) .. "s)")
_, low, t = H.Get(113)
check(low == 900 and t == DAY0 + (RAW - 1) * 86400 + 43200, "a past day keeps its midday stamp")
H.Note(111, 300, 300, now)
H.Note(112, 300, 300, now)
check(select(2, H.Get(111)) == 300 and select(2, H.Get(112)) == 300, "a look of our own right now is taken (got "
  .. tostring(select(2, H.Get(111))) .. ", " .. tostring(select(2, H.Get(112))) .. ")")
done = import()
check(done.auctionator == 0, "importing the same twice changes nothing (got " .. tostring(done.auctionator) .. ")")
Auctionator = nil

-- 2. a guildmate's time far ahead of the clock
now = I.Now()
guild("222,9999," .. (now + 400 * 86400) .. ",9999,5")
local r = hist()[222]
check(not (r and r.t and r.t > now + 300), "a guildmate's time 400 days ahead isn't kept")
check(not (r and r.l), "nor its last price, which has no time now")
H.Note(222, 100, 100, now)
check(select(2, H.Get(222)) == 100, "our own look is taken after it (got " .. tostring(select(2, H.Get(222))) .. ")")
-- a few minutes ahead is another PC's clock: taken
guild("223,800," .. (now + 120) .. ",800,2")
check(select(2, H.Get(223)) == 800, "two minutes ahead: taken")
-- one already saved ahead of the clock (an older copy took it): our look gets through, it isn't sent on, and
-- Prune puts it right
hist()[224] = { l = 9999, t = now + 400 * 86400, a = 9999, d = 5, src = "guild" }
hist()[225] = { l = 640, t = now + 10 * 3600, a = 600, d = 9, src = "auctionator" }
check(not H.Text():find("\n224,", 1, true), "a record ahead of the clock isn't sent to guildmates")
H.Note(225, 610, 610, now)
check(hist()[225].l == 610 and hist()[225].t == now, "a look of our own replaces a saved time ahead of the clock")
hist()[225] = { l = 640, t = now + 10 * 3600, a = 600, d = 9, src = "auctionator" }
H.Prune()
check(hist()[224] == nil, "Prune forgets a record stamped far ahead")
check(hist()[225] and hist()[225].t == now and hist()[225].a == 600, "Prune brings Auctionator's midday stamp back to now, the usual price kept")

-- 3. a guildmate's older usual price with more days behind it
for k = 9, 0, -1 do H.Note(333, 1000, 1000, now - k * 86400) end
r = hist()[333]
check(r.d == 10 and math.floor(r.a + 0.5) == 1000, "ours: 10 days at 10s")
guild("333,5000," .. (now - 55 * 86400) .. ",5000,40")
check(math.floor(r.a + 0.5) == 1000 and r.d == 10 and r.l == 1000, "a usual price last seen 55 days ago doesn't replace ours (got "
  .. tostring(r.a) .. " from " .. tostring(r.d) .. " days)")
guild("333,1200," .. (now - 2 * 86400) .. ",1200,40")
check(r.a == 1200 and r.d == 40 and r.l == 1000, "one seen 2 days ago from more days does; the last lowest stays ours")
-- an item this copy knows only from an addon's average (no time): a guildmate's is taken
hist()[334] = { a = 260, d = 1, src = "auctioneer" }
guild("334,300," .. (now - 30 * 86400) .. ",310,12")
check(hist()[334].a == 310 and hist()[334].l == 300, "no time of our own: the guildmate's figures are taken")
-- the day count from a guildmate stops where ours does
guild("335,300," .. (now - 3600) .. ",310,5000")
check(hist()[335] and hist()[335].d == 99, "a day count of 5000 is held to 99 (got " .. tostring(hist()[335] and hist()[335].d) .. ")")
guild("333,1300," .. (now - 3600) .. ",1300,100")
check(r.d <= 99, "and on an item we have (got " .. tostring(r.d) .. ")")

-- 4. History.Get with the id as text
local u1, l1, t1, d1 = H.Get(333)
local u2, l2, t2, d2 = H.Get("333")
check(u1 and u1 == u2 and l1 == l2 and t1 == t2 and d1 == d2, "Get('333') is Get(333) (got " .. tostring(u2) .. ")")

-- 5. an import stays in the auction house it began in
local key0 = MW.MarketKey()
local n = 0
local market0 = I.Market()
local realMarket = I.Market
local other = { hist = {} }
Auctionator = { Constants = { SCAN_DAY_0 = I.Now() - RAW * 86400 - 7200 }, Database = { db = {}, GetPriceHistory = function(self, key)
  n = n + 1
  if n == 100 then I.Market = function() return other end end   -- the auction house in use changes part way
  return { { rawDay = tostring(RAW - 1), minSeen = 100 + n } }
end } }
for id = 5001, 5200 do Auctionator.Database.db[tostring(id)] = "x" end
local finished
H.Import(function() finished = true end)
for _ = 1, 400 do Advance(0.05) if finished then break end end
I.Market = realMarket
check(finished and n == 200, "the import ran through (" .. n .. " items)")
check(next(other.hist) == nil, "nothing went into the other auction house's history")
local kept = 0
for id = 5001, 5200 do if market0.hist[id] then kept = kept + 1 end end
check(kept == 200, "all 200 went where the import began (got " .. kept .. ")")
check(MW.MarketKey() == key0, "same market after")
Auctionator = nil

print(failures == 0 and "FIX MWCHARTS HISTORY OK" or (failures .. " FIX MWCHARTS HISTORY FAILURES"))
