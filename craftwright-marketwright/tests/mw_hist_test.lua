-- Marketwright's price history: its own scans, and Hammerprice's, Auctionator's and Auctioneer's saved history
dofile(TEST_ROOT .. "/stubs.lua")
local after0 = C_Timer.After
C_Timer.After = function(d, fn) return after0(d > 0 and d or 1 / 60, fn) end
local failures = 0
local function check(cond, msg) if not cond then failures = failures + 1 print("FAIL: " .. msg) end end
local function Jump(sec) SERVER = SERVER + sec NOW = NOW + sec end

REPL = {}
C_AuctionHouse = C_AuctionHouse or {}
C_AuctionHouse.ReplicateItems = function() C_Timer.After(1, function() FireEvent("REPLICATE_ITEM_LIST_UPDATE") end) end
C_AuctionHouse.GetNumReplicateItems = function() return #REPL end
C_AuctionHouse.GetReplicateItemInfo = function(i)
  local r = REPL[i + 1]
  if not r then return nil end
  return "name", 1, r[2], 1, true, 1, 1, 0, 0, r[3], 0, false, nil, r[5], r[5], 0, r[1], true
end
C_AuctionHouse.GetReplicateItemTimeLeft = function(i) return REPL[i + 1][4] end
C_ChatInfo = C_ChatInfo or {}
C_ChatInfo.RegisterAddonMessagePrefix = function() return true end
C_ChatInfo.SendAddonMessage = function() return 0 end
function IsInGuild() return false end
Hammerprice = nil
for _, f in ipairs({ "Marketwright.lua", "Kit.lua", "AH.lua", "Inventory.lua", "Sync.lua", "Recipes.lua", "Crafters.lua", "History.lua", "Settings.lua" }) do
  assert(loadfile(MW_ROOT .. "/" .. f))("Marketwright", {})
end
local MW = Marketwright
FireEvent("ADDON_LOADED", "Marketwright")
MarketwrightDB.autoScan = true
FireEvent("PLAYER_LOGIN")
Advance(1)
local H = MW.History

-- own scans: the last lowest, and the usual price moving a step a day toward the typical
local function scan(rows)
  REPL = rows
  FireEvent("AUCTION_HOUSE_SHOW") Advance(6) FireEvent("AUCTION_HOUSE_CLOSED")
end
scan({ { 2589, 20, 400, 4, "Ann" }, { 2589, 20, 420, 4, "Bob" }, { 2592, 5, 1000, 4, "Cid" } })
local usual, low, t, days = H.Get(2589)
check(usual == 20 and low == 20 and t and days == 1, "first scan: linen 20 each (got " .. tostring(usual) .. " " .. tostring(low) .. ")")
Jump(86400)
scan({ { 2589, 20, 800, 4, "Ann" }, { 2592, 5, 1000, 4, "Cid" } })
usual, low, _, days = H.Get(2589)
local want = 20 + (40 - 20) * 2 / 15
check(low == 40 and math.abs(usual - math.floor(want + 0.5)) <= 1 and days == 2, "a day later at 40: usual steps toward it (got " .. tostring(usual) .. ")")
Jump(3600)
scan({ { 2592, 5, 1000, 4, "Cid" } })
check(MW.Item(2589) == nil, "linen not listed now")
check(H.Get(2589) == usual, "but its usual price stays")
-- the Forge's usual price, from every copy's scans: used once it's from as many days as this copy's own, or two weeks
local realFI = MW.ForgeItems
local FI = {}
MW.ForgeItems = function() return FI end
FI[2589] = { sold = 9, hrs = 40, usual = 33, udays = 1 }
check(H.Get(2589) == usual, "the Forge from fewer days than this copy's 2: this copy's")
FI[2589].udays = 2
local fu, fl, ft, fd, src = H.Get(2589)
check(fu == 33 and fl == 40 and ft and fd == 2 and src == "forge", "from as many: the Forge's, the last lowest still this copy's (got " .. tostring(fu) .. ", " .. tostring(src) .. ")")
local rec = MW.I.Market().hist[2589]
local realD = rec.d
rec.d = 40
FI[2589].udays = 13
check(H.Get(2589) == usual, "this copy from 40 days, the Forge from 13: this copy's")
FI[2589].udays = 14
check(H.Get(2589) == 33, "the Forge from two weeks: the Forge's, however long this copy has")
rec.d = realD
FI[777] = { sold = 1, hrs = 40, usual = 500, udays = 3 }
fu, fl, ft, fd = H.Get(777)
check(fu == 500 and fl == nil and ft == nil and fd == 3, "an item this copy never saw: the Forge's usual")
FI[2589] = { sold = 9, hrs = 40 }
check(H.Get(2589) == usual, "no usual from the Forge: this copy's")
MW.ForgeItems = realFI
-- the tooltip says so
local tip = {}
local fakeTip = { AddDoubleLine = function(self, l, r) tip[#tip + 1] = l .. " | " .. r end,
                  AddLine = function(self, l) tip[#tip + 1] = l end,
                  GetItem = function() return "Linen Cloth", "|cffffffff|Hitem:2589::::::::20:::::|h[Linen Cloth]|h|r" end }
GameTooltip.scripts.OnTooltipSetItem(fakeTip)
print("   tooltip: " .. tostring(tip[3]))
check(tip[3] and tip[3]:find("none listed  %(usually 23c, seen 60 min ago%)"), "none listed, usually 23c, seen an hour ago (got " .. tostring(tip[3]) .. ")")

-- Hammerprice's history
Hammerprice = { MarketDB = function() return { items = { ["4306"] = { b = 900, t = SERVER - 7200, v = 950 }, ["2589"] = { b = 10, t = SERVER - 99999, v = 12 } } } end }
-- Auctionator's: days since 2020-01-01, newest first
local DAY0 = SERVER - 2000 * 86400
local today = 2000
Auctionator = {
  Constants = { SCAN_DAY_0 = DAY0 },
  Database = {
    db = { ["4338"] = "x", ["14047"] = "x", ["g:2985:40"] = "x" },
    GetPriceHistory = function(self, key)
      if key == "4338" then
        return { { rawDay = tostring(today - 1), minSeen = 300, maxSeen = 320 }, { rawDay = tostring(today - 2), minSeen = 280 },
                 { rawDay = tostring(today - 5), minSeen = 340 } }
      elseif key == "14047" then
        return { { rawDay = tostring(today - 3), minSeen = 1500 } }
      end
      return {}
    end,
  },
}
-- Auctioneer's market value: only for crafting items nobody else has priced
local asked = {}
AucAdvanced = { API = { GetMarketValue = function(link)
  local id = tonumber(link:match("item:(%d+)"))
  asked[id] = true
  if id == 2996 then return 260, 30 end
  if id == 4338 then return 99999, 50 end
  return nil
end } }
local done
H.Import(function(ok, got) done = got end)
for _ = 1, 400 do Advance(0.05) if done then break end end
check(done, "import finished")
print(("  imported: Auctionator %d, Auctioneer %d"):format(done.auctionator, done.auctioneer))
check(done.hammerprice == nil and H.Get(4306) == nil, "nothing from Hammerprice: its silk isn't priced (got " .. tostring(H.Get(4306)) .. ")")
usual = H.Get(2589)
check(math.abs(usual - math.floor(want + 0.5)) <= 1, "our scans' linen (got " .. tostring(usual) .. ")")
usual, low, t, days = H.Get(4338)
check(usual == 307 and low == 300 and days == 3 and t == DAY0 + (today - 1) * 86400 + 43200,
  "Auctionator: 3 days, last 3s, usually about 3s 7c (got " .. tostring(usual) .. " " .. tostring(days) .. ")")
check(H.Get(2985) == nil, "gear keys with an item level left out")
usual, low, t = H.Get(2996)
check(usual == 260 and low == nil and t == nil, "Auctioneer: bolt of linen, a price with no date")
check(H.Get(4338) == 307, "Auctioneer doesn't replace what's known")
check(asked[2996] and not asked[4338], "only asked about what nothing priced")
-- prices Hammerprice brought in before: cleared, and ours kept
local hist = MW.I.Market().hist
hist[4306] = { l = 900, t = SERVER - 7200, a = 950, d = 1, src = "hammerprice" }
check(H.ClearHammerprice() == 1 and H.Get(4306) == nil and H.Get(4338) == 307, "Hammerprice's old prices cleared, the rest kept")
hist[4306] = { l = 900, t = SERVER - 7200, a = 950, d = 1, src = "hammerprice" }
FireEvent("PLAYER_LOGIN") Advance(31)
check(H.Get(4306) == nil, "and at every login, without being asked")
-- the same again changes nothing
local before = H.Get(4338)
done = nil
H.Import(function(ok, got) done = got end)
for _ = 1, 400 do Advance(0.05) if done then break end end
check(done.auctionator == 0 and H.Get(4338) == before, "importing the same twice changes nothing")

-- shared: only what a scan doesn't carry (items not listed now)
local text = H.Text()
check(text:find("\n4338,", 1, true) and not text:find("\n2592,", 1, true), "items not listed now go; listed ones don't")
local got = 0
for id, l, t2, a, d in text:gmatch("\n(%d+),(%d+),(%d+),(%d+),(%d+)") do got = got + 1 end
check(got >= 4, "lines for linen, silk, bolts, and more (got " .. got .. ")")
print(failures == 0 and "MW HIST OK" or (failures .. " MW HIST FAILURES"))
