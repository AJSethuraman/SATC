-- The scan bar: you can see a full scan was asked for, being read, and done
dofile(TEST_ROOT .. "/stubs.lua")
local after0 = C_Timer.After
C_Timer.After = function(d, fn) return after0(d > 0 and d or 1 / 60, fn) end
local failures = 0
local function check(cond, msg) if not cond then failures = failures + 1 print("FAIL: " .. msg) end end
REPL = {}
C_AuctionHouse = C_AuctionHouse or {}
C_AuctionHouse.ReplicateItems = function() C_Timer.After(2, function() FireEvent("REPLICATE_ITEM_LIST_UPDATE") end) end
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
FireEvent("PLAYER_LOGIN")
Advance(0.1)
for i = 1, 20000 do REPL[i] = { 2589, 1, 100 + i, 4, "Zed" } end
local bar
local function text() return bar and bar.text and bar.text.text or "" end
local seen = {}
local function look() bar = _G.MarketwrightScanBar if bar and bar.shown then MW.ScanBarUpdate() seen[#seen + 1] = text() end end
FireEvent("AUCTION_HOUSE_SHOW")
Advance(0.2) look()
check(bar and bar.shown, "a bar over the auction house")
check(text():find("starting"), "about to scan (got " .. text() .. ")")
Advance(3) look()
check(text():find("asked for"), "asked for, waiting on the server (got " .. text() .. ")")
for _ = 1, 40 do Advance(0.1) look() end
local reading, done = false, false
for _, t in ipairs(seen) do
  if t:find("reading the scan") then reading = true end
  if t:find("scan read, 20,?000 auctions") then done = true end
end
check(reading, "reading, with how far")
check(done, "then how many it read")
Advance(13) look()
check(text():find("next full scan in 15 min"), "then when the next one can go (got " .. text() .. ")")
FireEvent("AUCTION_HOUSE_CLOSED") Advance(0.2)
check(not bar.shown, "gone with the auction house")
for _, t in ipairs(seen) do if #t * 5.5 > 330 then failures = failures + 1 print("TOO LONG: " .. t) end end
print(failures == 0 and "MW BAR OK" or ("MW BAR FAILS " .. failures))
