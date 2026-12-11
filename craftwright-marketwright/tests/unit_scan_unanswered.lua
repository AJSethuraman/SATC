-- A full scan the server leaves unanswered holds sweeps for its first 90 s only; the asks after that go between
-- sweeps. The owner, 11 Dec 2026: "the last couple times i opened AH the MW scan just hung".
dofile(TEST_ROOT .. "/stubs.lua")
local after0 = C_Timer.After
C_Timer.After = function(d, fn) return after0(d > 0 and d or 1 / 60, fn) end
local failures = 0
local function check(cond, msg) if not cond then failures = failures + 1 print("FAIL: " .. msg) end end
function hooksecurefunc(t, name, f)
  local orig = t[name]
  t[name] = function(...) local r = { orig(...) } f(...) return unpack(r) end
end
C_ChatInfo = C_ChatInfo or {}
C_ChatInfo.RegisterAddonMessagePrefix = function() return true end
C_ChatInfo.SendAddonMessage = function() return 0 end
function IsInGuild() return false end
local shown = 0
C_AuctionHouse = C_AuctionHouse or {}
local A = C_AuctionHouse
A.IsThrottledMessageSystemReady = function() return true end
A.MakeItemKey = function(id) return { itemID = id, itemLevel = 0, itemSuffix = 0 } end
A.GetItemKeyInfo = function() return { isCommodity = true } end
A.GetBrowseResults = function()
  local out = {}
  for i = 1, shown do out[#out + 1] = { itemKey = { itemID = 2589 }, minPrice = 30, totalQuantity = 5 } end
  return out
end
A.HasFullBrowseResults = function() return false end
A.SendBrowseQuery = function() shown = 1 C_Timer.After(0.2, function() FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED") end) end
A.RequestMoreBrowseResults = function() shown = shown + 1 C_Timer.After(0.2, function() FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", {}) end) end
-- the server never answers a full scan
local asks = 0
A.ReplicateItems = function() asks = asks + 1 end
A.GetNumReplicateItems = function() return 0 end
for _, f in ipairs({ "Marketwright.lua", "Kit.lua", "AH.lua", "Inventory.lua", "Sync.lua", "Recipes.lua", "Crafters.lua",
                     "History.lua", "Settings.lua" }) do
  assert(loadfile(MW_ROOT .. "/" .. f))("Marketwright", {})
end
local MW = Marketwright
local AH = MW.AH
FireEvent("ADDON_LOADED", "Marketwright")
FireEvent("PLAYER_LOGIN")
Advance(0.1)
MarketwrightDB.autoScan = true
MarketwrightDB.lastRequest = 0
FireEvent("AUCTION_HOUSE_SHOW")
local function tick(sec) for k = 1, sec * 10 do if k % 10 == 0 then SERVER = SERVER + 1 end Advance(0.1) MW.ScanBarUpdate() end end
tick(5)
check(asks == 1, "asked for on opening (got " .. asks .. ")")
check(MW.ScanFirst() and AH.Sweep() ~= true, "the first ask: sweeps wait for it")
tick(MW.SCAN_ANSWER)
check(asks == 2, "no answer: asked again (got " .. asks .. ")")
check(not MW.ScanFirst(), "asked again: nothing waits for it")
check(AH.Sweep() == true, "a sweep runs while the second ask is out")
tick(MW.SCAN_ANSWER * 3)
check(not MW.ScanFirst(), "given up for 15 minutes: nothing waits")
print(failures == 0 and "SCAN UNANSWERED OK" or ("SCAN UNANSWERED FAILS " .. failures))
if failures > 0 then error(failures .. " check(s) failed") end
