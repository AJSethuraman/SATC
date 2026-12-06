-- Quick buy: one button at the bottom of the At the auction house list does the next flip, the most profit ready first,
-- then down the list (a check). It's lit the moment the auction house can take the next one, dim while it can't, and
-- a click while it's dim does nothing.
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[101] = { name = "Linen Cloth", icon = 8, stack = 20, sell = 100 }
ITEMS[102] = { name = "Green Sword", icon = 7, stack = 1, sell = 5000 }
ITEMS[103] = { name = "Iron Bar", icon = 7, stack = 20, sell = 200 }
ITEMS[104] = { name = "Grey Boots", icon = 7, stack = 1, sell = 120 }
local SOUNDS, CHANNELS = {}, {}
function PlaySound(s, ch) SOUNDS[#SOUNDS + 1] = s CHANNELS[#CHANNELS + 1] = ch end
C_AuctionHouse = C_AuctionHouse or {}
C_AuctionHouse.GetItemKeyInfo = function(key) return { isCommodity = (ITEMS[key.itemID] and ITEMS[key.itemID].stack or 1) > 1 } end
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
CraftwrightDB.autoRefresh = false
FireEvent("PLAYER_LOGIN")
local FL = Marketwright.Flips
FL.DB().on = true   -- vendor flips: off until turned on
FL.DB().flipMinGear = 100   -- gear at 1s each, as these were written for
Advance(0.1)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local MW, S = Marketwright, FL.S
local m = MW.I.Market()
local T0 = GetServerTime() - 600
-- the last scan: nothing under a vendor's price
m.prev = { t = T0, enc = "csv", veryLong = 4, data = "key,count,buyout,minBid,timeLeft,owner\n101,20,3000,0,4,\n103,20,8000,0,4," }
m.items = "101,150,20,150\n103,400,20,400"
m.scanAt, m.auctions, m.itemCount = T0, 2, 2
MW.I.ResetItems()
for id in pairs(ITEMS) do FL.SellPrice(id) end
-- sweeps: counted, nothing sent (the house is stood in for)
local SWEEPS, sweeping = 0, false
MW.AH.Sweep = function() SWEEPS = SWEEPS + 1 sweeping = true return true end
MW.AH.Sweeping = function() return sweeping and GetTime() or nil end
MW.AH.LastSweep = function() return nil end
CW.UI.Show() Advance(0.1)
FireEvent("AUCTION_HOUSE_SHOW") Advance(1.5)
FL.UI.Render() Advance(0.1)
check(SWEEPS == 1, "a sweep starts at the auction house (got " .. SWEEPS .. ")")
-- the sweep's page: a sword at 30s (a vendor pays 50s), boots at 1s 10c (10c under: not worth a click), bars at
-- 1s 50c (a vendor pays 2s, 30 of them)
AHCALLS = {}
local function key(id) return { itemID = id, itemLevel = 0, itemSuffix = 0 } end
MW.NoteBrowse({ { itemKey = key(102), minPrice = 3000, totalQuantity = 3 }, { itemKey = key(104), minPrice = 110, totalQuantity = 1 },
                { itemKey = key(103), minPrice = 150, totalQuantity = 30 }, { itemKey = key(101), minPrice = 150, totalQuantity = 20 } })
check(S.flipHot and S.flipHot[102] and S.flipHot[103], "the sword and the bars go to be searched")
check(not S.flipHot[104], "boots 10c under: not worth a click")
check(not S.flipHot[101], "linen over a vendor's price: no")
-- the searches go first, one at a time, as fast as the house allows
Advance(0.3)
check(AHCALLS[1] and AHCALLS[1][1] == "search" and (AHCALLS[1][2] == 102 or AHCALLS[1][2] == 103), "searched next (got "
  .. tostring(AHCALLS[1] and AHCALLS[1][2]) .. ")")
local first = AHCALLS[1][2]
if first == 102 then
  MW.AH.Deliver("item", 102, { { price = 3000, qty = 3, buyout = 3000, each = true, auctionID = 11 } }, true)
else
  MW.AH.Deliver("commodity", 103, { { price = 150, qty = 30 }, { price = 400, qty = 20 } }, true)
end
Advance(0.6)
check(AHCALLS[2] and AHCALLS[2][2] ~= first and AHCALLS[2][1] == "search", "then the other, without waiting 3 seconds (got "
  .. tostring(AHCALLS[2] and AHCALLS[2][2]) .. ")")
if first == 102 then MW.AH.Deliver("commodity", 103, { { price = 150, qty = 30 }, { price = 400, qty = 20 } }, true)
else MW.AH.Deliver("item", 102, { { price = 3000, qty = 3, buyout = 3000, each = true, auctionID = 11 } }, true) end
Advance(0.1)
local rows = FL.FlipRows()
local sw, bars
for _, r in ipairs(rows) do if r.id == 102 then sw = r elseif r.id == 103 then bars = r end end
check(sw and bars, "both on the list")
check(FL.FlipIsReady(sw) and FL.FlipIsReady(bars), "both ready: a click buys")
check(FL.FlipIsReady(rows[1]) and FL.FlipIsReady(rows[2]), "ready ones on top")
check(sw and sw.profit == 3 * 2000 and bars and bars.profit == 30 * 50, "profits: 3 swords +20s each, 30 bars +50c each")
check(#SOUNDS >= 1, "a sound")
FL.UI.Render() Advance(0.1)
check(CHANNELS[1] == "Master", "on the Master channel, heard with sound effects down (got " .. tostring(CHANNELS[1]) .. ")")
check(S.flipReady == sw, "the most profit is what the key buys")
-- beside the auction house: ready ones marked green
FL.UI.Render()
local mk
for _, f in ipairs(ALLFRAMES) do if rawget(f, "row") == bars and f:IsVisible() then mk = f.mark end end
check(mk and mk:IsShown() and mk.rgba and mk.rgba[2] > mk.rgba[1], "the bars' row: a green mark (ready)")
-- one already on the list ahead of them, not checked: the ready ones still go above it
local sf = MarketwrightFlips
local q = sf.buy
local function tick() sf:GetScript("OnUpdate")(sf, 0.1) end
local function label() return q.text:GetText() or "" end
check(q and q:IsShown(), "the quick buy button is there under the flips")
check(label() == "Buy 1 Green Sword  +20s", "it says what it does next: the most profit, gear an auction a click (got '" .. label() .. "')")
check(q:GetAlpha() == 1 and q.on, "lit: the house can take it")
-- one not checked, ahead of them on the list and worth more: the ready one still goes first
table.insert(FL.S.flips.rows, 1, { kind = "flip", id = 101, sell = 100, low = 90, n = 5, cost = 450, profit = 50000, ord = -1 })
tick()
check(label() == "Buy 1 Green Sword  +20s", "a ready one before one that needs a check (got '" .. label() .. "')")
table.remove(FL.S.flips.rows, 1)
tick()
-- the house busy: dim, and a click does nothing
local ready = true
MW.AH.Ready = function() return ready end
ready = false
tick()
check(q:GetAlpha() < 1 and not q.on, "the house busy: dim")
AHCALLS = {}
q:GetScript("OnClick")(q)
check(#AHCALLS == 0, "a click while dim: nothing sent")
-- ready again: lit on the next frame, no wait. No sound: this sword was heard when it was found ("i am hearing a
-- notification ... nothing changed", 5 Dec 2026)
Advance(1.1)
tick()
local heard = #SOUNDS
ready = true
tick()
check(q:GetAlpha() == 1 and q.on, "ready again: lit at once")
check(#SOUNDS == heard, "the same sword lit again: no sound (got " .. (#SOUNDS - heard) .. ")")
tick()
Advance(1.1)
FL.UI.QuickSync(true)
check(#SOUNDS == heard, "still lit: none")
FL.FlipPing() FL.FlipPing()
check(#SOUNDS == heard + 1 and CHANNELS[#CHANNELS] == "Master", "two at once: one sound")
-- a click: the sword bid on; gear goes again without waiting for the last. Craftwright's old key still does it.
q:GetScript("OnClick")(q)
Craftwright_QuickBuy()
q:GetScript("OnClick")(q)
local bids = 0
for _, c in ipairs(AHCALLS) do if c[1] == "bid" and c[2] == 11 then bids = bids + 1 end end
check(bids == 3, "two clicks and Craftwright's old key: three bids on the sword (got " .. bids .. ")")
for _ = 1, 3 do FireEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 11) Advance(0.05) end
tick()
check(label() == "Buy 30 Iron Bar  +15s", "then the bars (got '" .. label() .. "')")
-- a commodity: the price is asked; dim until the house has answered and it's paid
AHCALLS = {}
q:GetScript("OnClick")(q)
check(AHCALLS[1] and AHCALLS[1][1] == "start" and AHCALLS[1][2] == 103, "a click asks the bars' price")
tick()
check(not q.on and q:GetAlpha() < 1, "dim while the last one is still going")
q:GetScript("OnClick")(q)
check(#AHCALLS == 1, "a click meanwhile: nothing more")
FireEvent("COMMODITY_PRICE_UPDATED", 150, 4500)
Advance(1)
check(AHCALLS[2] and AHCALLS[2][1] == "confirm", "the price came: paid by itself")
FireEvent("COMMODITY_PURCHASE_SUCCEEDED")
Advance(0.1)
-- one not checked lately: the button checks it
check(label() == "Nothing to buy" and not q.on, "both bought, nothing left: says so, dim (got '" .. label() .. "')")
table.insert(FL.S.flips.rows, { kind = "flip", id = 101, sell = 100, low = 90, n = 5, cost = 450, profit = 50, ord = 9 })
FL.UI.Render()
check(label() == "Check Linen Cloth" and q.on, "next, one not checked lately: a check (got '" .. label() .. "')")
AHCALLS = {}
q:GetScript("OnClick")(q)
check(AHCALLS[1] and AHCALLS[1][1] == "search" and AHCALLS[1][2] == 101, "a click searches it")
-- a long name: the name goes before anything is cut
ITEMS[105] = { name = "Bracers of the Unbelievably Long and Winding Item Name of the Ages", icon = 7, stack = 20, sell = 300 }
FL.SellPrice(105)
FL.S.checking = nil
FL.FlipFound(105, { { price = 100, qty = 20 } }, "commodity")
FL.S.flipReady = nil
FL.UI.Render()
check(label() == "Buy 20  +40s" and not label():find("%.%.%."), "too long with the name: the count and profit, no cut (got '" .. label() .. "')")
-- nothing left: the button goes
for _, r in ipairs(FL.S.flips.rows) do r.done = true end
FL.UI.Render()
check(label() == "Nothing to buy" and not q.on, "no flips left: nothing to buy")
-- the key: in Marketwright's Bindings.xml, named in Key Bindings, and there to call. Craftwright's old one stays,
-- so a key set on it before still buys.
local function read(path)
  local f = io.open(TEST_ROOT .. path)
  local xml = f and f:read("*a") or ""
  if f then f:close() end
  return xml
end
local mxml, cxml = read("/../Marketwright/Bindings.xml"), read("/../Craftwright/Bindings.xml")
check(mxml:find('name="MARKETWRIGHT_FLIPBUY"', 1, true) and mxml:find("Marketwright_FlipBuy()", 1, true), "the Buy key is bound")
check(cxml:find('name="CRAFTWRIGHT_QUICKBUY"', 1, true) and cxml:find("Craftwright_QuickBuy()", 1, true), "Craftwright's old key is kept")
local toc = read("/../Marketwright/Marketwright.toc")
check(toc:find("Bindings.xml", 1, true), "Marketwright's toc loads its Bindings.xml")
for _, xml in ipairs({ mxml, cxml }) do
  for name, body in xml:gmatch('name="([%w_]+)".->%s*([%w_]+)%(%)') do
    check(type(_G["BINDING_NAME_" .. name]) == "string", name .. ": named in Key Bindings")
    check(type(_G[body]) == "function", name .. ": " .. body .. " is there")
  end
end
print(fails == 0 and "FLIP QUICK OK" or ("FLIP QUICK FAILS " .. fails))
