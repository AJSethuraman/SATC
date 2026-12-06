-- A stack on the flip list that isn't checked lately goes straight to the game's price: the quote is the check. The
-- owner, 5 Dec 2026: "why do i have to check then buy". Bought only if a vendor still pays the minimum more; turned
-- down, the next press checks. Not for gear (a buy needs the auction, which only a search gives), nor for what isn't
-- worth the minimum, nor without the gold. A straight buy lighting the button plays no sound: it isn't checked.
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[103] = { name = "Iron Bar", icon = 7, stack = 20, sell = 200 }
ITEMS[102] = { name = "Green Sword", icon = 7, stack = 1, sell = 5000 }
local SOUNDS = {}
function PlaySound(s) SOUNDS[#SOUNDS + 1] = s end
C_AuctionHouse = C_AuctionHouse or {}
C_AuctionHouse.MakeItemKey = C_AuctionHouse.MakeItemKey or function(id) return { itemID = id } end
C_AuctionHouse.GetItemKeyInfo = function(key) return { isCommodity = (ITEMS[key.itemID] and ITEMS[key.itemID].stack or 1) > 1 } end
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
CraftwrightDB.autoRefresh = false
FireEvent("PLAYER_LOGIN")
local FL = Marketwright.Flips
FL.DB().on = true   -- vendor flips: off until turned on
FL.DB().startByClick = true
Advance(0.1)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local MW, S = Marketwright, FL.S
FL.SellPrice(103) FL.SellPrice(102)
MW.AH.Sweep = function() return false end
MW.AH.Sweeping = function() return nil end
MW.AH.LastSweep = function() return GetTime() end
FL.FlipWatchList = function() return {} end
CW.UI.Show() Advance(0.1)
FireEvent("AUCTION_HOUSE_SHOW") Advance(1.5)
FL.FlipRowNext = function() return nil end   -- nothing checked by itself here: the press is what's tested
local function rows(list) S.flips = { rows = list } FL.FlipRows = function() return S.flips.rows end end
-- 30 bars seen at 1s 50c (a vendor pays 2s): +15s
local bars = { kind = "flip", id = 103, sell = 200, low = 150, n = 30, cost = 4500, profit = 1500, ord = 1, t = CW.Now(), src = "scan" }
rows({ bars })
local a = FL.FlipNext()
check(a and a.direct and a.n == 30 and a.pay == 4500 and a.can, "a stack seen under: a straight buy (got " .. tostring(a and a.n) .. ")")
check(FL.UI.QuickLabel(a) == "Buy 30 Iron Bar  +15s", "the button says buy (got " .. FL.UI.QuickLabel(a) .. ")")
local heard = #SOUNDS
FL.UI.Render() Advance(0.1)   -- the list on screen, with its button lit
FL.UI.QuickSync(true)
check(#SOUNDS == heard, "no sound for it: it isn't checked")
AHCALLS = {}
Marketwright_FlipBuy()
check(AHCALLS[1] and AHCALLS[1][1] == "start" and AHCALLS[1][2] == 103 and AHCALLS[1][3] == 30, "one press: the game's price for 30, no search")
-- the price: 46s, a vendor pays 60s: bought by itself
FireEvent("COMMODITY_PRICE_UPDATED", 153, 4600)
Advance(1)
check(AHCALLS[2] and AHCALLS[2][1] == "confirm", "worth it: paid (got " .. tostring(AHCALLS[2] and AHCALLS[2][1]) .. ")")
FireEvent("COMMODITY_PURCHASE_SUCCEEDED")
Advance(0.1)
check(bars.done, "bought")

-- dearer now than a vendor's price less the minimum: not bought, and the next press checks
bars = { kind = "flip", id = 103, sell = 200, low = 150, n = 30, cost = 4500, profit = 1500, ord = 1, t = CW.Now(), src = "scan" }
rows({ bars })
AHCALLS = {}
Marketwright_FlipBuy()
FireEvent("COMMODITY_PRICE_UPDATED", 197, 5950)   -- +50c: under the 1s minimum
Advance(0.5)
check(AHCALLS[#AHCALLS][1] == "cancel" and not S.quote, "not worth the minimum now: cancelled")
check(S.msg and S.msg.text == "Not worth it at today's prices. Press to check.", "said why (got " .. tostring(S.msg and S.msg.text) .. ")")
a = FL.FlipNext()
check(a and not a.n and FL.UI.QuickLabel(a) == "Check Iron Bar", "the next press: a check (got " .. FL.UI.QuickLabel(a) .. ")")
AHCALLS = {}
Marketwright_FlipBuy()
check(AHCALLS[1] and AHCALLS[1][1] == "search", "it searches")
MW.AH.Deliver("commodity", 103, { { price = 150, qty = 10 } }, true)
Advance(0.1)
check(not bars.noDirect, "checked: a straight buy can go again later")
-- no price at all (fewer listed than asked): the next press checks too
FL.CancelPurchase()
bars.live, bars.n, bars.cost = nil, 30, 4500
AHCALLS = {}
FL.FlipDo(bars)
check(S.quote and S.quote.flip and S.quote.flip.direct, "straight to the price")
FireEvent("COMMODITY_PRICE_UNAVAILABLE")
Advance(0.1)
check(bars.noDirect and not S.quote, "no price: the next press checks")

-- gear: a check, never straight to a buy
local sword = { kind = "flip", id = 102, sell = 5000, low = 3000, n = 1, cost = 3000, profit = 2000, ord = 1, t = CW.Now(), src = "scan" }
rows({ sword })
a = FL.FlipNext()
check(a and not a.n and not a.direct, "gear: a check (got " .. tostring(a and a.n) .. ")")
-- not worth the minimum on what was seen: a check
local thin = { kind = "flip", id = 103, sell = 200, low = 195, n = 10, cost = 1950, profit = 50, ord = 1, t = CW.Now(), src = "scan" }
rows({ thin })
check(FL.FlipDirect(thin) == nil, "under the minimum: no straight buy")
-- not enough gold for all of it: a check (it buys what the gold allows)
bars = { kind = "flip", id = 103, sell = 200, low = 150, n = 30, cost = 4500, profit = 1500, ord = 1, t = CW.Now(), src = "scan" }
MONEY = 4000
check(FL.FlipDirect(bars) == nil, "not enough gold: no straight buy")
MONEY = 500000
-- no count seen (only the lowest): a check
bars.n, bars.cost = nil, nil
check(FL.FlipDirect(bars) == nil, "no count seen: no straight buy")

print(fails == 0 and "FLIP DIRECT OK" or ("FLIP DIRECT FAILS " .. fails))
