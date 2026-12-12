-- What vendor flips made: bought, then sold to a vendor (Marketwright's Sell button beside the vendor, or by hand), this
-- session and in all
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[101] = { name = "Linen Cloth", icon = 8, stack = 20, sell = 100 }
ITEMS[102] = { name = "Green Sword", icon = 7, stack = 1, sell = 5000 }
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
local MW = Marketwright
local m = MW.I.Market()
local T0 = GetServerTime() - 600
m.prev = { t = T0, enc = "csv", veryLong = 4, data = "key,count,buyout,minBid,timeLeft,owner\n"
  .. "101,20,1500,0,4,\n101,20,1800,0,4,\n102,1,3000,0,4," }
m.items = "101,75,40,90\n102,3000,1,3000"
m.scanAt, m.auctions, m.itemCount = T0, 3, 2
MW.I.ResetItems()
CW.UI.Show() Advance(0.1)
FireEvent("AUCTION_HOUSE_SHOW") Advance(1.5)
FL.UI.Render() Advance(0.1)
local by = {}
for _, r in ipairs(FL.S.flips.rows) do by[r.id] = r end
-- buy 40 linen for 33s and the sword for 30s
FL.FlipDo(by[101])
MW.AH.Deliver("commodity", 101, { { price = 75, qty = 20 }, { price = 90, qty = 20 } }, true)
Advance(0.1)
FireEvent("COMMODITY_PRICE_UPDATED", 82.5, 3300) Advance(0.5)
FireEvent("COMMODITY_PURCHASE_SUCCEEDED") Advance(0.1)
FL.FlipDo(by[102])
MW.AH.Deliver("item", 102, { { price = 3000, qty = 1, buyout = 3000, auctionID = 11 } }, true)
Advance(0.1)
FL.FlipDo(by[102])
FireEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 11) Advance(0.1)
local life = FL.DB().flipBook.life
check(life.bought == 41 and life.paid == 6300, "bought: 41 for 63s (got " .. life.bought .. ", " .. life.paid .. ")")
FireEvent("AUCTION_HOUSE_CLOSED") Advance(0.1)
-- the linen came straight to your bags (a commodity: no mail, as on Forever); the sword's mail says what you paid
MAILS = { { kind = "buyer", name = "Green Sword", bid = 3000, n = 1, daysLeft = 30 } }
function GetInboxNumItems() return #MAILS end
function GetInboxInvoiceInfo(i) local m = MAILS[i] return m.kind or "seller", m.name, nil, m.bid, m.bid, 0, m.cut or 0, 0, 0, 0, m.n end
function GetInboxHeaderInfo(i) local m = MAILS[i] return nil, nil, "Auction House", "x", m.bid - (m.cut or 0), 0, m.daysLeft end
function GetInboxItem() return nil end
C_Item.GetItemInfoInstant = function(name) for id, it in pairs(ITEMS) do if it.name == name then return id end end end
local function readMail() FireEvent("MAIL_SHOW") FireEvent("MAIL_INBOX_UPDATE") FireEvent("MAIL_CLOSED") end
readMail()
Advance(1)
AddItem(101, 60) AddItem(102, 1)
-- at a vendor: one click sells the flips, not your own linen
local use = C_Container.UseContainerItem
C_Container.UseContainerItem = function(b, s)
  local e = BAGS[b][s]
  if e and FL.S.merchant then MONEY = MONEY + ITEMS[e.itemID].sell * e.stackCount end
  use(b, s)
  C_Timer.After(0.05, function() FireEvent("BAG_UPDATE_DELAYED") end)
end
FireEvent("MERCHANT_SHOW") Advance(0.1)
local a = FL.FlipSellAction()
print("  " .. tostring(a.label) .. " | " .. tostring(a.sub))
check(a.label == "Sell 41 vendor flips" and a.sub == "For 90s: +27s over what they cost", "the button: sell them (got " .. tostring(a.label) .. ")")
-- beside the vendor: Marketwright's Sell button, Craftwright or not
local sellF = _G.MarketwrightFlipSell
check(sellF and sellF:IsShown() and sellF.button.text.text == "Sell 41 vendor flips", "beside the vendor: the Sell button (got "
  .. tostring(sellF and sellF.button.text.text) .. ")")
PRINTS = {}
a.run()
Advance(2)
check(CountBags(101) == 20 and CountBags(102) == 0, "the flips sold, your own 20 linen kept (linen left " .. CountBags(101) .. ")")
check(life.sold == 41 and life.got == 9000 and math.abs(FL.FlipMade(life) - 2700) < 0.01, "counted: 41 sold for 90s, +27s")
FireEvent("MERCHANT_CLOSED") Advance(0.1)
local said = table.concat(PRINTS, "\n")
print(said)
check(said:find("vendor flips: sold 41 for 90s, %+27s over what they cost. This session %+27s, in all %+27s."), "said once the vendor closed")
-- by hand: bought one more sword, sold with a right-click: counted too
FL.FlipNoteBuy(102, 1, 2000)
AddItem(102, 1)
FireEvent("MERCHANT_SHOW") Advance(0.1)
for bag = 0, 4 do for sl = 1, BAGSIZE do local e = BAGS[bag][sl] if e and e.itemID == 102 then C_Container.UseContainerItem(bag, sl) end end end
Advance(2)   -- judged once the bags and gold are still (F.WATCH_SETTLE)
check(life.sold == 42 and math.abs(FL.FlipMade(life) - 5700) < 0.01, "a sale by hand counted: +30s more (made " .. FL.FlipMade(life) .. ")")
FireEvent("MERCHANT_CLOSED") Advance(0.1)
-- /craft flips says what they've made
PRINTS = {}
SlashCmdList.MARKETWRIGHT("flips") Advance(0.1)
said = table.concat(PRINTS, "\n")
check(said:find("vendor flips made this session %+57s %(42 sold%); in all %+57s %(42 sold for 1g 40s%)"), "/craft flips: what they made (got " .. said:sub(1, 200) .. ")")
-- a new session: the session starts again, all of it stays
check(FL.FlipMade(FL.S.flipSession) == 5700, "this session")

-- Marketwright's Your sales: the flips are in it, each a line marked vendor, with their profit
local w = MW.Charts.MyWeek()
local lin, sw
for _, it in ipairs(w.items) do
  if it.name == "Linen Cloth" then lin = it elseif it.name == "Green Sword" then sw = it end
end
check(w.n == 42 and w.net == 14000, "42 sold for 1g 40s (got " .. w.n .. ", " .. w.net .. ")")
-- what each cost comes with the sale from Craftwright's flips: the linen sent no mail, the second sword none either
check(lin and lin.vendor and lin.n == 40 and lin.net == 4000 and lin.profit == 700 and lin.costed == 40,
  "linen: 40 to a vendor for 40s, +7s over the 33s paid, with no mail (got " .. tostring(lin and lin.profit) .. ")")
check(sw and sw.vendor and sw.n == 2 and sw.costed == 2 and sw.profit == 5000, "swords: 2 sold for 1g, +50s over the 30s and 20s paid (got "
  .. tostring(sw and sw.profit) .. ", " .. tostring(sw and sw.costed) .. ")")
check(w.costed == 42 and w.profit == 5700, "the week: all 42 costed, +57s, the same as Craftwright's flips (got " .. w.profit .. ")")
-- the sword the mail is for was the one sold to the vendor: that flip used it up, so it costs no later resale
local lot = MW.Inventory.Lots()[102]
check(lot and #lot == 1 and lot[1].n == 1 and lot[1].each == 3000, "the sword's lot from the mail")
local AHSALE = { t = GetServerTime(), id = 102, n = 1, net = 4750, name = "Green Sword" }
local every = MW.Inventory.Sales(MW.Today() - 29, MW.Today(), true, true)
every[#every + 1] = AHSALE
local cs = MW.Inventory.SaleCosts(every)
check(cs[AHSALE] == nil, "an auction house sale of a sword after: not costed from the sword the vendor got")
for sale in pairs(cs) do check(not sale.vendor, "a vendor flip keeps its own cost, none from the lots") end
MW.Charts.ShowMySales()
local seen = {}
for _, fs in ipairs(FONTSTRINGS) do if fs:IsVisible() and fs.text then seen[#seen + 1] = fs.text end end
local all = table.concat(seen, " | ")
check(all:find("40  Linen Cloth (vendor)", 1, true), "on screen: marked vendor (got " .. all .. ")")
-- not a share of the auction house's sales
check(#MW.Inventory.Sales(MW.Today() - 1, MW.Today(), true) == 0, "the auction house's sales: none")
check(#MW.Inventory.Sales(MW.Today() - 1, MW.Today(), true, true) == 3, "with the vendor's: three")
check(CW.LearnedShare(101, 0.5) == nil, "your share of linen's market: not from vendor sales")
-- an auction house sale alike (40 linen for 40s) on the first look at the mail: still counted
MW.Inventory.Characters()[MW.Me()].inbox = nil
MAILS = { { name = "Linen Cloth", bid = 4000, cut = 0, n = 40, daysLeft = 30 } }
readMail()
check(#MW.Inventory.Sales(MW.Today() - 1, MW.Today(), true) == 1, "the auction house's sale counted, not taken for the vendor's")
local lines = 0
for _, it in ipairs(MW.Charts.MyWeek().items) do if it.name == "Linen Cloth" then lines = lines + 1 end end
check(lines == 2, "linen: a line for the vendor's, one for the auction house's (got " .. lines .. ")")
-- more sold at once than the book holds (All At Once's burst: every stack gone before the bags say so): only the flips
-- booked, with their share of the gold. 6 Dec 2026: 40 Shadow Silk with 8 on the book went down as "8 for 4g".
for bag = 0, 4 do for sl = 1, BAGSIZE do local e = BAGS[bag][sl] if e and e.itemID == 101 then BAGS[bag][sl] = nil end end end
FL.FlipNoteBuy(101, 5, 300)
AddItem(101, 25)   -- 5 flips, 20 your own
local sold0, got0, made0 = life.sold, life.got, FL.FlipMade(life)
FireEvent("MERCHANT_SHOW") Advance(0.1)
for bag = 0, 4 do for sl = 1, BAGSIZE do local e = BAGS[bag][sl] if e and e.itemID == 101 then C_Container.UseContainerItem(bag, sl) end end end
Advance(2)   -- judged once the bags and gold are still (F.WATCH_SETTLE)
check(CountBags(101) == 0, "all 25 sold")
check(life.sold == sold0 + 5 and life.got == got0 + 500 and math.abs(FL.FlipMade(life) - made0 - 200) < 0.01,
  "5 flips booked for 5s (their share), +2s (got " .. (life.sold - sold0) .. " for " .. (life.got - got0) .. ")")
FireEvent("MERCHANT_CLOSED") Advance(0.1)
print(fails == 0 and "FLIPBOOK OK" or ("FLIPBOOK FAILS " .. fails))
