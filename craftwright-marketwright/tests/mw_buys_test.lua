-- A stack bought at the auction house comes straight to your bags and sends no mail, so it's noted as the game
-- confirms it: the price the game said for it, whoever bought it (the auction house window, Craftwright). A mail for
-- the same buy, should one come, isn't a second. A vendor flip sold with its own cost uses up the newest lot before
-- it, so what you bought earlier to resell keeps its cost for the resale.
dofile(TEST_ROOT .. "/stubs.lua")
function hooksecurefunc(t, name, f)
  local orig = t[name]
  t[name] = function(...) local r = { orig(...) } f(...) return unpack(r) end
end
ITEMS[101] = { name = "Linen Cloth", icon = 8, stack = 20, sell = 10 }
ITEMS[102] = { name = "Heavy Silk Bandage", icon = 8, stack = 20, sell = 100 }
C_AuctionHouse = C_AuctionHouse or {}
local ASKED = {}
C_AuctionHouse.StartCommoditiesPurchase = function(id, n) ASKED[#ASKED + 1] = { "start", id, n } end
C_AuctionHouse.ConfirmCommoditiesPurchase = function(id, n) ASKED[#ASKED + 1] = { "confirm", id, n } end
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
FireEvent("PLAYER_LOGIN")
Advance(0.1)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local MW = Marketwright
local Inv = MW.Inventory
local function Lots(id) return Inv.Lots()[id] or {} end
local function Buy(id, n, total, ok)
  C_AuctionHouse.StartCommoditiesPurchase(id, n)
  if total then FireEvent("COMMODITY_PRICE_UPDATED", total / n, total) end
  C_AuctionHouse.ConfirmCommoditiesPurchase(id, n)
  FireEvent(ok == false and "COMMODITY_PURCHASE_FAILED" or "COMMODITY_PURCHASE_SUCCEEDED")
  Advance(1)
end

-- bought: 20 linen for 15s, the price the game said
Buy(101, 20, 1500)
check(#ASKED == 2, "the game was still asked (the hooks only watch)")
local l = Lots(101)
check(#l == 1 and l[1].n == 20 and l[1].each == 75 and l[1].how == "bought" and l[1].direct, "a lot: 20 at 75c, as bought (got " .. #l .. ")")
-- the price changes before you confirm: the last one the game said
C_AuctionHouse.StartCommoditiesPurchase(102, 10)
FireEvent("COMMODITY_PRICE_UPDATED", 30, 300)
FireEvent("COMMODITY_PRICE_UPDATED", 32, 320)
C_AuctionHouse.ConfirmCommoditiesPurchase(102, 10)
FireEvent("COMMODITY_PURCHASE_SUCCEEDED")
Advance(1)
check(#Lots(102) == 1 and Lots(102)[1].each == 32, "the price as last said: 32c each (got " .. tostring(Lots(102)[1] and Lots(102)[1].each) .. ")")
-- failed: nothing
Buy(101, 5, 400, false)
check(#Lots(101) == 1, "a purchase that failed: no lot")
-- a success with no price seen (or none asked for): nothing guessed
FireEvent("COMMODITY_PURCHASE_SUCCEEDED")
Advance(1)
check(#Lots(101) == 1 and #Lots(102) == 1, "a success with no buy seen: no lot")
C_AuctionHouse.StartCommoditiesPurchase(101, 5)
FireEvent("COMMODITY_PURCHASE_SUCCEEDED")
Advance(1)
check(#Lots(101) == 1, "no price came: no lot")

-- a mail for the same buy (same thing, as many, for the same): not a second lot; a different one is
MAILS = { { kind = "buyer", name = "Linen Cloth", bid = 1600, n = 20, daysLeft = 30 } }
function GetInboxNumItems() return #MAILS end
function GetInboxInvoiceInfo(i) local m = MAILS[i] return m.kind or "seller", m.name, nil, m.bid, m.bid, 0, m.cut or 0, 0, 0, 0, m.n end
function GetInboxHeaderInfo(i) local m = MAILS[i] return nil, nil, "Auction House", "x", m.bid - (m.cut or 0), 0, m.daysLeft end
function GetInboxItem() return nil end
C_Item.GetItemInfoInstant = function(name) for id, it in pairs(ITEMS) do if it.name == name then return id end end end
local function readMail() FireEvent("MAIL_SHOW") FireEvent("MAIL_INBOX_UPDATE") FireEvent("MAIL_CLOSED") Advance(1) end
readMail()
check(#Lots(101) == 2 and not Lots(101)[1].mailed, "a mail for another buy (16s, not 15s): a lot of its own (got " .. #Lots(101) .. ")")
MAILS[2] = { kind = "buyer", name = "Linen Cloth", bid = 1500, n = 20, daysLeft = 30 }
readMail()
check(#Lots(101) == 2 and Lots(101)[1].mailed, "the mail for the buy already noted: the same lot (got " .. #Lots(101) .. ")")

-- a vendor flip and a resale of the same thing: bandages bought to resell (10 at 32c), then 20 more cheap to flip
-- (20 at 20c), the 20 sold to a vendor for what Craftwright paid, then 10 resold on the auction house
Advance(60)
Buy(102, 20, 400)
Advance(60)
local flip = { t = MW.I.Now(), id = 102, n = 20, net = 2000, vendor = true, cost = 400, name = "Heavy Silk Bandage" }
Advance(60)
local resale = { t = MW.I.Now(), id = 102, n = 10, net = 600, name = "Heavy Silk Bandage" }
local cs = Inv.SaleCosts({ flip, resale })
check(cs[flip] == nil, "the flip: its own cost, none from the lots")
check(cs[resale] and cs[resale].n == 10 and cs[resale].cost == 320, "the resale: the 10 at 32c bought to resell, not the flip's 20c (got "
  .. tostring(cs[resale] and cs[resale].cost) .. ")")

print(fails == 0 and "BUYS OK" or ("BUYS FAILS " .. fails))
