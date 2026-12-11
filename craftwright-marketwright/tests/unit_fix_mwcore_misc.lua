-- Hour-of-day weights are per auction house; turned off, another add-on's full scan is left alone; chat lines.
dofile(TEST_ROOT .. "/stubs.lua")
local failures = 0
local function check(cond, msg) if not cond then failures = failures + 1 print("FAIL: " .. msg) end end
REPL = {}
C_AuctionHouse = C_AuctionHouse or {}
C_AuctionHouse.ReplicateItems = function() end
C_AuctionHouse.GetNumReplicateItems = function() return #REPL end
C_AuctionHouse.GetReplicateItemInfo = function(i)
  local r = REPL[i + 1]
  if not r then return nil end
  return "name", 1, r[2], 1, true, 1, 1, 0, 0, r[3], 0, false, nil, r[5], r[5], 0, r[1], true
end
C_AuctionHouse.GetReplicateItemTimeLeft = function(i) return REPL[i + 1][4] end
C_ChatInfo = C_ChatInfo or {}
C_ChatInfo.RegisterAddonMessagePrefix = C_ChatInfo.RegisterAddonMessagePrefix or function() return true end
C_ChatInfo.SendAddonMessage = function() return 0 end
for _, f in ipairs({ "Marketwright.lua", "Kit.lua", "AH.lua", "Inventory.lua", "Sync.lua", "Recipes.lua", "Crafters.lua", "History.lua", "Settings.lua" }) do
  assert(loadfile(MW_ROOT .. "/" .. f))("Marketwright", {})
end
local MW = Marketwright
FireEvent("ADDON_LOADED", "Marketwright")
MarketwrightDB.autoScan = false
FireEvent("PLAYER_LOGIN")
Advance(0.1)
local CHAT = {}
MW.ChatFrame = function() return { AddMessage = function(_, l) CHAT[#CHAT + 1] = l end } end
local function said(pat) for _, l in ipairs(CHAT) do if l:find(pat, 1, true) then return l end end end

-- 1. hour weights: home busy in the evening, the neutral house busy at night, the same number of spans in each
local function At(d, h)
  local t = SERVER - d * 86400
  t = t - (tonumber(date("%H", t)) * 3600 + tonumber(date("%M", t)) * 60 + tonumber(date("%S", t))) + h * 3600
  return t
end
local function Fill(m, quietH, busyH)
  m.days, m.spans, m.pairs = {}, {}, {}
  for d = 1, 3 do
    local quiet, busy = {}, {}
    for i = 1, 40 do quiet[1000 + i] = i <= 10 and 4 or nil busy[1000 + i] = 4 end
    MW.I.AddSales(m, At(d, quietH), At(d, quietH + 4), quiet, "test", "q" .. d, "me")
    MW.I.AddSales(m, At(d, busyH), At(d, busyH + 4), busy, "test", "b" .. d, "me")
  end
end
local home = MW.Market()
Fill(home, 8, 18)
MW.S.neutral = "Test-Neutral"
local neutral = MW.Market()
check(neutral ~= home, "a neutral house has a market of its own")
Fill(neutral, 18, 8)
check(#neutral.spans == #home.spans, "the same number of spans in each")
MW.S.neutral = nil
local wh = MW.HourWeights(14)
check(wh[19] > 1 and wh[9] < 1, "home: evening busy (got " .. wh[19] .. " " .. wh[9] .. ")")
MW.S.neutral = "Test-Neutral"
local wn = MW.HourWeights(14)
check(wn ~= wh, "the neutral house gets weights of its own, not home's")
check(wn[9] > 1 and wn[19] < 1, "neutral: morning busy (got " .. wn[9] .. " " .. wn[19] .. ")")
MW.S.neutral = nil
check(MW.HourWeights(14)[19] > 1, "and home's again on the way back")

-- 2. chat lines
ITEMS[2589] = { name = "Linen Cloth", icon = 1, stack = 20, sell = 13 }
check(MW.StatusLines()[1]:find("/mw scan", 1, true) and not MW.StatusLines()[1]:find("scans on its own", 1, true),
  "auto scan off: not told it scans on its own (got " .. MW.StatusLines()[1] .. ")")
MarketwrightDB.autoScan = true
check(MW.StatusLines()[1]:find("scans on its own", 1, true), "auto scan on: scans on its own")
MarketwrightDB.autoScan = false
for i = 1, 50 do REPL[i] = { 2589, 1, 100 + i, 4, "Zed" } end
FireEvent("AUCTION_HOUSE_SHOW")
Advance(0.2)
FireEvent("REPLICATE_ITEM_LIST_UPDATE")
Advance(10)
check(said("read 50 auctions of 1 item."), "one item: 'item' (got " .. table.concat(CHAT, " / ") .. ")")
check(said("Sales from"), "no Forge: sales come from scans")
-- the Forge has the sales: the lines don't say they come from scans
MW.Brain = { at = SERVER, markets = { [MW.MarketKey()] = { [2589] = { sold = 5, hrs = 10 } } } }
local line
for _, l in ipairs(MW.StatusLines()) do if l:find("last scan", 1, true) then line = l end end
check(line and not line:find("Sales from", 1, true), "Forge figures: the status line doesn't count scan hours (got " .. tostring(line) .. ")")
MW.Brain = nil
for _, l in ipairs(MW.StatusLines()) do if l:find("last scan", 1, true) then line = l end end
check(line and line:find("Sales from", 1, true), "no Forge: it does")
FireEvent("AUCTION_HOUSE_CLOSED")

-- 3. turned off: a full scan another add-on asked for is left alone, and nothing is said
local m = MW.Market()
local was = m.scanAt
Advance(1000) SERVER = SERVER + 1000
MW.SetOn(false)
CHAT = {}
for i = 1, 70 do REPL[i] = { 2589, 1, 100 + i, 4, "Zed" } end
FireEvent("AUCTION_HOUSE_SHOW")
Advance(0.2)
FireEvent("REPLICATE_ITEM_LIST_UPDATE")
Advance(10)
check(not said("read "), "off: nothing said of the scan (got " .. table.concat(CHAT, " / ") .. ")")
check(m.scanAt == was and m.auctions == 50, "off: the saved scan is left as it was")
check(not MW.S.listWaiting and not MW.S.reading, "off: nothing waits to be read")
FireEvent("AUCTION_HOUSE_CLOSED")
check(m.scanAt == was, "off: closing the house reads nothing either")
-- back on: the next list is read, and no wait was started by the one ignored
MW.SetOn(true)
CHAT = {}
FireEvent("AUCTION_HOUSE_SHOW")
Advance(0.2)
FireEvent("REPLICATE_ITEM_LIST_UPDATE")
Advance(10)
check(m.auctions == 70 and said("read 70 auctions"), "on again: read (got " .. tostring(m.auctions) .. ")")

-- 4. the wait for the server's answer: the bar and the retry use the one figure
MW.S.asked = GetTime() - 100
MW.SCAN_ANSWER = 200
check(MW.ScanFirst(), "an ask 100 s old still counts with a 200 s wait")
local bar = _G.MarketwrightScanBar
if bar then
  MW.S.ahOpen = true
  MW.ScanBarUpdate()
  local text = bar.text and bar.text.text or ""
  check(text:find("waiting on the server", 1, true), "and the bar says so (got " .. text .. ")")
end
MW.SCAN_ANSWER = 90

print(failures == 0 and "unit_fix_mwcore_misc OK" or ("unit_fix_mwcore_misc: " .. failures .. " FAILED"))
