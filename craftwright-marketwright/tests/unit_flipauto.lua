-- The rows on the flip list are checked by themselves, ahead of the watch list, so a press buys rather than checks.
-- The owner, 5 Dec 2026, on "Check Runecloth": "that is what i'm trying to skip. just queue it so i can buy it".
-- One found worth buying plays the flip sound; one not ready again after a minute is checked again; one gone isn't.
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[101] = { name = "Linen Cloth", icon = 8, stack = 20, sell = 100 }
ITEMS[103] = { name = "Iron Bar", icon = 7, stack = 20, sell = 200 }
ITEMS[104] = { name = "Runecloth", icon = 7, stack = 20, sell = 400 }
ITEMS[105] = { name = "Silk Cloth", icon = 7, stack = 20, sell = 150 }
ITEMS[106] = { name = "Mageweave Cloth", icon = 7, stack = 20, sell = 250 }
local SOUNDS = {}
function PlaySound(s) SOUNDS[#SOUNDS + 1] = s end
C_AuctionHouse = C_AuctionHouse or {}
C_AuctionHouse.GetItemKeyInfo = function(key) return { isCommodity = (ITEMS[key.itemID] and ITEMS[key.itemID].stack or 1) > 1 } end
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
CraftwrightDB.autoRefresh = false
FireEvent("PLAYER_LOGIN")
local FL = Marketwright.Flips
FL.DB().on = true   -- vendor flips: off until turned on
FL.DB().startByClick = true   -- the owner's client: the game wants a press for the price
Advance(0.1)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local MW, S = Marketwright, FL.S
for id in pairs(ITEMS) do FL.SellPrice(id) end
MW.AH.Sweep = function() return false end
MW.AH.Sweeping = function() return nil end
MW.AH.LastSweep = function() return GetTime() end
FL.FlipWatchList = function() return { 101 } end   -- the watch list: linen, searched round and round
CW.UI.Show() Advance(0.1)
FireEvent("AUCTION_HOUSE_SHOW") Advance(1.5)
local function searched()
  local out = {}
  for _, c in ipairs(AHCALLS) do if c[1] == "search" then out[#out + 1] = c[2] end end
  return out
end

-- two rows from the scan, not checked
S.flips = S.flips or {}
S.flips.rows = {
  { kind = "flip", id = 103, sell = 200, low = 150, n = 30, cost = 4500, profit = 1500, ord = 1, t = CW.Now(), src = "scan" },
  { kind = "flip", id = 104, sell = 400, low = 300, n = 20, cost = 6000, profit = 2000, ord = 2, t = CW.Now(), src = "scan" },
}
local bars, rune = S.flips.rows[1], S.flips.rows[2]
FL.FlipRows = function() return S.flips.rows end   -- held as they are: no scan to work them out again
AHCALLS = {}
S.watch = nil
Advance(0.3)
local s = searched()
check(s[1] == 103, "the top row first, before the watch list (got " .. tostring(s[1]) .. ")")
local heard = #SOUNDS
MW.AH.Deliver("commodity", 103, { { price = 150, qty = 30 }, { price = 400, qty = 20 } }, true)
Advance(0.1)
check(FL.FlipIsReady(bars), "checked by itself: ready")
check(#SOUNDS == heard + 1, "with the sound (got " .. (#SOUNDS - heard) .. ")")
Advance(1)
s = searched()
check(s[2] == 104, "then the next row (got " .. tostring(s[2]) .. ")")
MW.AH.Deliver("commodity", 104, { { price = 500, qty = 20 } }, true)   -- over the vendor price now: gone
Advance(0.1)
check(rune.gone, "nothing under now: gone")
Advance(1)
s = searched()
check(s[3] == 101, "then the watch list (got " .. tostring(s[3]) .. ")")
MW.AH.Deliver("commodity", 101, { { price = 150, qty = 20 } }, true)
-- a press buys the ready one: no check
AHCALLS = {}
Marketwright_FlipBuy()
check(AHCALLS[1] and AHCALLS[1][1] == "start" and AHCALLS[1][2] == 103, "a press buys (got " .. tostring(AHCALLS[1] and AHCALLS[1][1]) .. ")")
FL.CancelPurchase()
Advance(0.1)
-- two more: silk made ready by the sweep (not by this), and mageweave the house never answers
local silk = { kind = "flip", id = 105, sell = 150, low = 100, n = 20, cost = 2000, profit = 1000, ord = 3, t = CW.Now(), src = "scan" }
local mage = { kind = "flip", id = 106, sell = 250, low = 200, n = 20, cost = 4000, profit = 1000, ord = 4, t = CW.Now(), src = "scan" }
table.insert(S.flips.rows, silk)
table.insert(S.flips.rows, mage)
FL.FlipLive(silk, "commodity", { { price = 100, qty = 20 } }, false, true)
check(FL.FlipIsReady(silk), "silk ready from the sweep")
-- within the minute: the ready ones left alone, mageweave asked once
AHCALLS = {}
Advance(30)
local early, silkN, mageN = 0, 0, 0
for _, id in ipairs(searched()) do
  if id == 103 then early = early + 1 elseif id == 105 then silkN = silkN + 1 elseif id == 106 then mageN = mageN + 1 end
end
check(early == 0, "ready: left alone within the minute (got " .. early .. ")")
check(silkN == 0, "ready from the sweep: not searched (got " .. silkN .. ")")
check(mageN == 1, "no answer: asked once a minute, not over and over (got " .. mageN .. ")")
-- a minute on, the ready one has gone stale: checked again by itself; the gone one isn't
bars.live.at = GetTime() - 61
Advance(61)
local again, runeAgain = 0, 0
for _, id in ipairs(searched()) do
  if id == 103 then again = again + 1 elseif id == 104 then runeAgain = runeAgain + 1 end
end
check(again >= 1, "stale after a minute: checked again (got " .. again .. ")")
check(runeAgain == 0, "gone: not checked again (got " .. runeAgain .. ")")

print(fails == 0 and "FLIP AUTO OK" or ("FLIP AUTO FAILS " .. fails))
