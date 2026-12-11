-- At a vendor, from the review of 11 Dec 2026:
--   a repair's gold is not a short-paid sale (no wrong vendor price learned), and a full-price sale unlearns one;
--   a vendor's refusal is only blamed on an item when one kind was used just before it, and a paid sale unlearns it;
--   flips that left your bags away from a vendor come off the book, so "Sell N vendor flips" never sells your own;
--   a vendor that pays under half for one kind is still booked (a loss), and a loss never reads "+-".
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[101] = { name = "Linen Cloth", icon = 8, stack = 20, sell = 100 }
ITEMS[102] = { name = "Green Sword", icon = 7, stack = 1, sell = 5000 }
ITEMS[108] = { name = "Odd Thing", icon = 7, stack = 20, sell = 1000 }
ITEMS[111] = { name = "Wool Cloth", icon = 8, stack = 20, sell = 100 }
ITEMS[112] = { name = "Silk Cloth", icon = 8, stack = 20, sell = 100 }
ITEMS[113] = { name = "Mageweave Cloth", icon = 8, stack = 20, sell = 100 }
ITEMS[114] = { name = "Bottled Scream", icon = 8, stack = 20, sell = 250 }
function hooksecurefunc(t, name, f)
  if type(t) == "string" then t, name, f = _G, t, name end
  local orig = t[name]
  t[name] = function(...) local r = { orig(...) } f(...) return unpack(r) end
end
function RepairAllItems() end
ERR_VENDOR_DOESNT_BUY = "The merchant doesn't want that item."
-- the vendor: pays PAYS[id] (else the game's figure), refuses REFUSE; the item stays in its slot a moment, as in the game
local PAYS, REFUSE = {}, {}
local use = C_Container.UseContainerItem
C_Container.UseContainerItem = function(b, s)
  local e = BAGS[b][s]
  if not (e and Marketwright.Flips.S.merchant) or REFUSE[e.itemID] then return end
  local id, n = e.itemID, e.stackCount
  C_Timer.After(0.05, function()
    MONEY = MONEY + (PAYS[id] or ITEMS[id].sell) * n
    use(b, s)
    FireEvent("PLAYER_MONEY") FireEvent("BAG_UPDATE_DELAYED")
  end)
end
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
CraftwrightDB.autoRefresh = false
FireEvent("PLAYER_LOGIN")
local FL = Marketwright.Flips
local MW = Marketwright
FL.DB().on = true
Advance(0.1)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local d = FL.DB()

local function useAll(id)
  for b = 0, 4 do for s = 1, BAGSIZE do local e = BAGS[b][s] if e and e.itemID == id then C_Container.UseContainerItem(b, s) end end end
end
local function held(id) local _, h = FL.FlipBook() return h[id] and h[id].n or 0 end
local life = select(1, FL.FlipBook()).life

-- 1. a repair, then a sale a moment later: the 5s is not the linen coming up short
FL.SellPrice(101)
FL.FlipNoteBuy(101, 20, 1000)
AddItem(101, 20)
FireEvent("MERCHANT_SHOW") Advance(0.1)
RepairAllItems()
MONEY = MONEY - 500 FireEvent("PLAYER_MONEY")
Advance(0.3)
PRINTS = {}
useAll(101)
Advance(3)
check(not (d.vendorPaid and d.vendorPaid[101]), "a repair before the sale: no lower vendor price learned (got "
  .. tostring(d.vendorPaid and d.vendorPaid[101]) .. ")")
check(FL.SellPrice(101) == 100, "Linen Cloth still 1s")
check(not table.concat(PRINTS, "\n"):find("the vendor paid", 1, true), "and nothing said about it")
check(held(101) == 0 and life.got == 2000, "the sale is booked at what the vendor paid for it, 20s (got " .. tostring(life.got) .. ")")
FireEvent("MERCHANT_CLOSED") Advance(0.1)

-- 1b. a repair of one item (no RepairAllItems) after the sale, in the same moment
FL.SellPrice(111)
AddItem(111, 20)
FireEvent("MERCHANT_SHOW") Advance(0.1)
useAll(111)
Advance(0.2)
MONEY = MONEY - 500 FireEvent("PLAYER_MONEY")
Advance(3)
check(not (d.vendorPaid and d.vendorPaid[111]), "a one-item repair after the sale: no lower price learned")
FireEvent("MERCHANT_CLOSED") Advance(0.1)

-- 1c. a wrong lower price from before: a sale that pays the game's figure in full puts it right
d.vendorPaid = d.vendorPaid or {}
d.vendorPaid[101] = 75
check(FL.SellPrice(101) == 75, "set up: flips use 75c")
AddItem(101, 20)
FireEvent("MERCHANT_SHOW") Advance(0.1)
PRINTS = {}
useAll(101)
Advance(3)
check(d.vendorPaid[101] == nil and FL.SellPrice(101) == 100, "paid 1s each: back to 1s (got " .. tostring(FL.SellPrice(101)) .. ")")
check(table.concat(PRINTS, "\n"):find("Linen Cloth: the vendor paid 1s each. Flips use 1s again.", 1, true),
  "and says so (got " .. table.concat(PRINTS, " | ") .. ")")
FireEvent("MERCHANT_CLOSED") Advance(0.1)
-- a vendor that still pays the lower figure: it stays
d.vendorPaid[101] = 75
PAYS[101] = 75
AddItem(101, 20)
FireEvent("MERCHANT_SHOW") Advance(0.1)
useAll(101)
Advance(3)
check(d.vendorPaid[101] == 75, "paid 75c again: 75c stays")
FireEvent("MERCHANT_CLOSED") Advance(0.1)
PAYS[101] = nil
d.vendorPaid[101] = nil

-- 2. a refused item, then the next one used before the refusal arrives: neither is learned
REFUSE[108] = true
FL.SellPrice(102) FL.SellPrice(108)
AddItem(108, 5) AddItem(102, 1)
FireEvent("MERCHANT_SHOW") Advance(0.1)
useAll(108)
useAll(102)
PRINTS = {}
FireEvent("UI_ERROR_MESSAGE", 0, ERR_VENDOR_DOESNT_BUY)
check(not (d.noVendor and d.noVendor[102]), "the item used after the refused one is not blamed")
check(FL.SellPrice(102) == 5000, "Green Sword keeps its vendor price (got " .. tostring(FL.SellPrice(102)) .. ")")
check(not (d.noVendor and d.noVendor[108]), "two kinds used: which was refused isn't known, nothing learned")
Advance(3.5)
FireEvent("MERCHANT_CLOSED") Advance(0.1)
-- sold alone, it's learned as before (several stacks of one kind count as one)
AddItem(108, 25)
FireEvent("MERCHANT_SHOW") Advance(0.1)
useAll(108)
FireEvent("UI_ERROR_MESSAGE", 0, ERR_VENDOR_DOESNT_BUY)
check(d.noVendor and d.noVendor[108] == true and FL.SellPrice(108) == 0, "used alone and refused: learned")
FireEvent("MERCHANT_CLOSED") Advance(0.1)
-- a use from long before doesn't count against a later one
RemoveItem(108, 30)
d.noVendor[108] = nil d.sellPrices[108] = 1000
AddItem(108, 5) AddItem(112, 20)
FireEvent("MERCHANT_SHOW") Advance(0.1)
useAll(112)
Advance(4)
useAll(108)
FireEvent("UI_ERROR_MESSAGE", 0, ERR_VENDOR_DOESNT_BUY)
check(d.noVendor[108] == true, "another kind sold 4 s before: the refusal is still this one's")
FireEvent("MERCHANT_CLOSED") Advance(0.1)

-- 2b. a way back: an item wrongly marked that a vendor then pays for
REFUSE[108] = nil
check(FL.Refused(108) and FL.SellPrice(108) == 0, "set up: Odd Thing is off vendor flips")
FireEvent("MERCHANT_SHOW") Advance(0.1)
PRINTS = {}
useAll(108)
Advance(3)
check(not FL.Refused(108) and FL.SellPrice(108) == 1000, "a vendor paid for it: back at its price (got " .. tostring(FL.SellPrice(108)) .. ")")
check(table.concat(PRINTS, "\n"):find("Odd Thing: a vendor bought it. Back on vendor flips.", 1, true),
  "and says so (got " .. table.concat(PRINTS, " | ") .. ")")
FireEvent("MERCHANT_CLOSED") Advance(0.1)

-- 3. flips that left your bags away from a vendor come off the book
FL.SellPrice(112)
FL.FlipNoteBuy(112, 20, 1000)
AddItem(112, 20) FireEvent("BAG_UPDATE_DELAYED") Advance(0.1)
check(held(112) == 20, "bought and in the bags: held")
-- to the bank: still yours, still held
local stack
for b = 0, 4 do for s = 1, BAGSIZE do local e = BAGS[b][s] if e and e.itemID == 112 then stack, BAGS[b][s] = e, nil end end end
BAGS[-1][1] = stack
FireEvent("BAG_UPDATE_DELAYED") Advance(0.1)
check(held(112) == 20, "moved to the bank: still held (got " .. held(112) .. ")")
BAGS[-1][1] = nil
AddItem(112, 20) FireEvent("BAG_UPDATE_DELAYED") Advance(0.1)
-- mailed away (or crafted with, or posted)
RemoveItem(112, 20) FireEvent("BAG_UPDATE_DELAYED") Advance(0.1)
check(held(112) == 0, "mailed away: off the book (got " .. held(112) .. ")")
check(not FL.FlipBookText():find("bought and not sold yet", 1, true), "and /mw flips no longer counts them (got " .. FL.FlipBookText() .. ")")
-- your own stack of the same, farmed later
AddItem(112, 20) FireEvent("BAG_UPDATE_DELAYED") Advance(0.1)
FireEvent("MERCHANT_SHOW") Advance(0.1)
check(FL.FlipSellAction() == nil, "your own Silk Cloth is not offered as vendor flips")
FireEvent("MERCHANT_CLOSED") Advance(0.1)
RemoveItem(112, 20) FireEvent("BAG_UPDATE_DELAYED") Advance(0.1)
-- your own beside the flips: using your own takes none off the book
FL.FlipNoteBuy(113, 20, 1000) FL.SellPrice(113)
AddItem(113, 40) FireEvent("BAG_UPDATE_DELAYED") Advance(0.1)
RemoveItem(113, 20) FireEvent("BAG_UPDATE_DELAYED") Advance(0.1)
check(held(113) == 20, "20 of 40 used, 20 flips held: the 20 left are the flips (got " .. held(113) .. ")")
RemoveItem(113, 5) FireEvent("BAG_UPDATE_DELAYED") Advance(0.1)
local _, hh = FL.FlipBook()
check(held(113) == 15 and math.abs(hh[113].paid - 750) < 0.01, "5 more gone: 15 held, at what those cost (got " .. held(113) .. ")")
RemoveItem(113, 15) FireEvent("BAG_UPDATE_DELAYED") Advance(0.1)
check(held(113) == 0, "the rest gone: none held")
-- 25 of 40 gone in one go: your own 20 first, then 5 of the flips
FL.FlipNoteBuy(113, 20, 1000)
AddItem(113, 40) FireEvent("BAG_UPDATE_DELAYED") Advance(0.1)
RemoveItem(113, 25) FireEvent("BAG_UPDATE_DELAYED") Advance(0.1)
check(held(113) == 15, "25 of 40 gone at once: your own 20 first, 15 flips held (got " .. held(113) .. ")")
RemoveItem(113, 15) FireEvent("BAG_UPDATE_DELAYED") Advance(0.1)
-- gear waits in the mail: not in the bags yet is not gone
FL.FlipNoteBuy(102, 1, 3000)
RemoveItem(102, 1)
FireEvent("BAG_UPDATE_DELAYED") Advance(0.1)
check(held(102) == 1, "a sword still in the mail stays on the book")
AddItem(102, 1) FireEvent("BAG_UPDATE_DELAYED") Advance(0.1)
check(held(102) == 1, "collected: held")
-- sold at a vendor: booked there, as before
local sold0 = life.sold
FireEvent("MERCHANT_SHOW") Advance(0.1)
local a = FL.FlipSellAction()
check(a and a.label == "Sell 1 vendor flips", "at a vendor: the sword is offered (got " .. tostring(a and a.label) .. ")")
useAll(102) Advance(3)
FireEvent("MERCHANT_CLOSED") Advance(0.1)
check(held(102) == 0 and life.sold == sold0 + 1, "sold to the vendor: booked once")

-- 4. one kind, and the vendor pays a fifth of what was said: a sale all the same, booked as the loss it is
FL.SellPrice(114)
FL.FlipNoteBuy(114, 20, 3000)
AddItem(114, 20) FireEvent("BAG_UPDATE_DELAYED") Advance(0.1)
PAYS[114] = 50
local got0, cost0 = life.got, life.cost
FireEvent("MERCHANT_SHOW") Advance(0.1)
PRINTS = {}
useAll(114) Advance(3)
check(d.vendorPaid[114] == 50, "the vendor's 50c is believed")
check(held(114) == 0 and life.got == got0 + 1000 and math.abs(life.cost - cost0 - 3000) < 0.01,
  "and the 20 are booked: 10s in for what cost 30s (got " .. (life.got - got0) .. ")")
FireEvent("MERCHANT_CLOSED") Advance(0.1)
local said = table.concat(PRINTS, "\n")
check(said:find("vendor flips: sold 20 for 10s, 20s under what they cost.", 1, true), "said as a loss (got " .. said .. ")")
check(not said:find("+-", 1, true), "never +-")

-- 5. a loss in words: no "+-"
check(FL.Signed(2700) == "+27s" and FL.Signed(-1000) == "-10s" and FL.Signed(0) == "+" .. FL.Money(0), "Signed: +27s, -10s")
check(FL.Signed(-0.4) == "+" .. FL.Money(0), "a rounding's worth under nothing is nothing, not -0c")
FL.S.flipSession.got, FL.S.flipSession.cost = 1000, 1500
check(FL.FlipBookText():find("this session -5s", 1, true) and not FL.FlipBookText():find("+-", 1, true),
  "/mw flips: a session's loss reads -5s (got " .. FL.FlipBookText() .. ")")
PAYS[114] = nil
d.vendorPaid[114] = nil
FL.FlipNoteBuy(111, 20, 3000)
AddItem(111, 20) FireEvent("BAG_UPDATE_DELAYED") Advance(0.1)
FireEvent("MERCHANT_SHOW") Advance(0.1)
a = FL.FlipSellAction()
check(a and a.sub == "For 20s: 10s under what they cost", "the Sell box: a loss says under (got " .. tostring(a and a.sub) .. ")")
MW.Flips.UI.Render() Advance(0.1)
local sellF = _G.MarketwrightFlipSell
local line = sellF and sellF.line and (sellF.line.text or (sellF.line.GetText and sellF.line:GetText()))
check(line and not tostring(line):find("+-", 1, true) and tostring(line):find("-10s", 1, true), "beside the vendor: -10s (got " .. tostring(line) .. ")")
FireEvent("MERCHANT_CLOSED") Advance(0.1)

-- 6. a sale whose item has no name yet: no made-up name goes in Your sales
local noted
local keep = MW.Inventory and MW.Inventory.NoteVendorSale
if keep then
  MW.Inventory.NoteVendorSale = function(id, n, got, name, cost) noted = { id = id, name = name } end
  FL.FlipNoteBuy(999, 1, 10)
  FL.FlipNoteSold(999, 1, 20)
  check(noted and noted.id == 999 and noted.name == nil, "an item with no name yet: none passed on (got " .. tostring(noted and noted.name) .. ")")
  FL.FlipNoteBuy(101, 1, 10)
  FL.FlipNoteSold(101, 1, 20)
  check(noted and noted.name == "Linen Cloth", "a known one: its name")
  MW.Inventory.NoteVendorSale = keep
end

print(fails == 0 and "unit_fix_mwflips_vendor OK" or ("unit_fix_mwflips_vendor FAILS " .. fails))
