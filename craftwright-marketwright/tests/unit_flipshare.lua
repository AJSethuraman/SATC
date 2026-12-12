-- Craftwright and Marketwright's vendor flips share the auction house (6 Dec 2026). The house takes one message at a
-- time, so while something you pressed for in Craftwright is out (a price check, a buy, a post) it tells Marketwright
-- (MW.Flips.Hold) and flip searches wait; while a flip's check or buy is out, Craftwright's buy waits. Craftwright reads
-- what vendors refuse from Marketwright, and its list at the auction house goes beside Marketwright's.
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[101] = { name = "Linen Cloth", icon = 8, stack = 20, sell = 100 }
ITEMS[103] = { name = "Iron Bar", icon = 7, stack = 20, sell = 200 }
ITEMS[2840] = { name = "Copper Bar", icon = 1, stack = 20, sell = 2 }
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
CraftwrightDB.autoRefresh = false
FireEvent("PLAYER_LOGIN")
local FL = Marketwright.Flips
FL.DB().on = true   -- vendor flips: off until turned on
Advance(0.1)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local MW, S = Marketwright, FL.S
for id in pairs(ITEMS) do FL.SellPrice(id) end
MW.AH.Sweep = function() return false end
MW.AH.Sweeping = function() return nil end
MW.AH.LastSweep = function() return GetTime() end
FL.FlipWatchList = function() return { 103 } end
local function searches(id)
  local n = 0
  for _, c in ipairs(AHCALLS) do if c[1] == "search" and (not id or c[2] == id) then n = n + 1 end end
  return n
end
-- every watch search answered at once (nothing under a vendor's price), so the watch is never stuck on one
local answer = MW.AH.Search
MW.AH.Search = function(id)
  answer(id)
  if id == 103 and not (S.checking and S.checking.id == 103) then
    C_Timer.After(0.05, function() MW.AH.Deliver("commodity", 103, { { price = 250, qty = 20 } }, true) end)
  end
  return true
end
AHCALLS = {}
FireEvent("AUCTION_HOUSE_SHOW") Advance(1)
check(CW.S.ctx.ah and FL.UI.Shown(), "at the auction house: Marketwright's flip list")
Advance(3)
check(searches(103) >= 3, "flips watched (got " .. searches(103) .. ")")

-- Craftwright's buy: its price asked, flips hold
AHCALLS = {}
CW.StartPurchase(2840, 20, 40)
check(AHCALLS[1] and AHCALLS[1][1] == "start" and AHCALLS[1][2] == 2840, "Craftwright asks its price")
check(FL.Held() == "Craftwright", "Marketwright told at once")
Advance(3)
check(searches() == 0, "no flip searches while it's out")
local bars = { kind = "flip", id = 103, sell = 200, low = 150, n = 30, cost = 4500, profit = 1500, ord = 1, t = MW.I.Now(), src = "scan", noDirect = true }
S.flips.rows = { bars }
FL.FlipDo(bars)
check(searches() == 0 and not S.checking and S.flipWant and S.msg.text:find("next, when the auction house is free", 1, true),
  "a flip press waits its turn, and says so (got " .. tostring(S.msg.text) .. ")")
-- Craftwright's buy done: flips go again
FireEvent("COMMODITY_PRICE_UPDATED", 2, 40) Advance(0.5)
CW.ConfirmPurchase()
FireEvent("COMMODITY_PURCHASE_SUCCEEDED") Advance(0.3)
check(not CW.S.quote and not FL.Held(), "Craftwright's buy done: the hold's let go")
check(searches(103) == 1 and S.checking and not S.flipWant, "the waiting press goes by itself (got " .. searches(103) .. ")")

-- a flip's check out: Craftwright's buy waits for it
CW.S.quote = nil
AHCALLS = {}
CW.StartPurchase(2840, 20, 40)
check(#AHCALLS == 0 and not CW.S.quote, "Craftwright's buy waits while a flip's check is out")
check(CW.S.msg and CW.S.msg.text == "Waiting for the auction house on a vendor flip. Click again.", "and says so (got "
  .. tostring(CW.S.msg and CW.S.msg.text) .. ")")
MW.AH.Deliver("commodity", 103, { { price = 150, qty = 30 } }, true)
Advance(0.1)
FL.CancelPurchase()
check(not FL.Out(), "the flip's done")
CW.StartPurchase(2840, 20, 40)
check(AHCALLS[#AHCALLS][1] == "start" and AHCALLS[#AHCALLS][2] == 2840, "then Craftwright's goes")
CW.CancelPurchase()

-- Craftwright's prices searched when the house opens: the flip watch waits for them, a flip press doesn't
CW.S.refresh = { queue = { 2840 }, total = 1, done = 0, money = true, cur = 2840, deadline = GetTime() + 60 }
Advance(0.3)
check(FL.Held(true) == "Craftwright" and not FL.Held(), "its price check: a background hold")
AHCALLS = {}
Advance(3)
check(searches(103) == 0, "the watch waits for it")
bars.live, bars.gone, bars.noDirect, S.flipReady = nil, nil, true, nil
AHCALLS = {}
FL.FlipDo(bars)
check(searches(103) == 1, "a flip press still goes")
MW.AH.Deliver("commodity", 103, { { price = 150, qty = 30 } }, true)
Advance(0.1)
FL.CancelPurchase()
CW.S.refresh = nil
Advance(0.3)

-- what vendors refuse: learned in Marketwright, read by Craftwright
check(CW.SellPrice(101) == 100 and CW.VendorPrice(101, 100) == 100, "linen: a vendor pays 1s")
FL.NoVendor(101)
check(CW.Refused(101) and CW.SellPrice(101) == 0 and CW.VendorPrice(101, 100) == 0, "refused at a vendor: nothing in Craftwright too")

-- Craftwright's list at the auction house goes beside Marketwright's
CW.UI.Hide()
local shop = _G.CraftwrightShop
shop:Hide()
CW.UI.RenderShop()
check(shop:IsShown() and shop.points[1] and shop.points[1][2] == _G.MarketwrightFlips, "Craftwright's list beside the flip list")
-- placed beside the auction house before the flip list showed: it moves over when that does
local house = CreateFrame("Frame", nil, UIParent)
shop:ClearAllPoints()
shop:SetPoint("TOPLEFT", house, "TOPRIGHT", 6, 0)
shop.docked = house
CW.UI.RenderShop()
check(shop.points[1] and shop.points[1][2] == _G.MarketwrightFlips, "the flip list showed after it: moved beside it")
-- one you dragged stays where you put it
shop.docked = nil
shop:ClearAllPoints()
shop:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
CW.UI.RenderShop()
check(shop.points[1] and shop.points[1][2] == UIParent, "dragged: left where it is")

-- /craft flips: Marketwright's now
local said = {}
local realPrint = print
print = function(t) said[#said + 1] = tostring(t) end
SlashCmdList.CRAFTWRIGHT("flips")
print = realPrint
check(table.concat(said, "\n"):find("vendor flips are in Marketwright now: /mw flips.", 1, true), "/craft flips points to /mw flips")

-- Craftwright off: its hold's let go
CW.S.quote = { id = 2840, n = 1, at = GetTime() }
Advance(0.3)
check(FL.Held() == "Craftwright", "held")
SlashCmdList.CRAFTWRIGHT("off")
check(not FL.Held(), "Craftwright off: let go")
print(fails == 0 and "FLIP SHARE OK" or ("FLIP SHARE FAILS " .. fails))
