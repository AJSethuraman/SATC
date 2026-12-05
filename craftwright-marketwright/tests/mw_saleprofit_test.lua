-- Your sales' profit: what you paid (the auction house's mail for what you bought) or the materials when you made it
-- (Craftwright), matched to each sale oldest first, in Marketwright's "Your sales".
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[2840] = { name = "Copper Bar", icon = 1, stack = 20, sell = 2 }
ITEMS[2853] = { name = "Copper Bracers", icon = 5, stack = 1, sell = 20 }
RECIPES[2663] = { spell = 2663, name = "Copper Bracers", skill = "Blacksmithing", item = 2853, makes = 1, reagents = { 2840, 2 }, yellow = 20, grey = 60, rank = 1 }
MARKET[2840] = 100; MARKET[2853] = 5000
KNOWN[2663] = true
MAILS = {}
function GetInboxNumItems() return #MAILS end
function GetInboxInvoiceInfo(i) local m = MAILS[i] return m.kind or "seller", m.name, nil, m.bid, m.bid, 0, m.cut or 0, 0, 0, 0, m.n end
function GetInboxHeaderInfo(i) local m = MAILS[i] return nil, nil, "Auction House", "x", m.bid - (m.cut or 0), 0, m.daysLeft end
function GetInboxItem() return nil end
C_Item = C_Item or {}
C_Item.GetItemInfoInstant = function(name) for id, it in pairs(ITEMS) do if it.name == name then return id end end end
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
FireEvent("PLAYER_LOGIN")
Advance(0.1)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local MW = Marketwright
MW.Item = function(id) if id == 2853 then return 5000, 30, 5200, CW.Now() - 60, 2 elseif id == 2840 then return 90, 500, 100, CW.Now() - 60 end end
local function readMail() FireEvent("MAIL_SHOW") FireEvent("MAIL_INBOX_UPDATE") FireEvent("MAIL_CLOSED") end

-- 4.5 days ago you bought 4 bracers at 10s each
MAILS = { { kind = "buyer", name = "Copper Bracers", bid = 4000, n = 4, daysLeft = 25.5 } }
readMail()
local lots = MW.Inventory.Lots()[2853]
check(lots and #lots == 1 and lots[1].n == 4 and lots[1].each == 1000 and lots[1].how == "bought", "the purchase: 4 at 10s")
readMail()
check(#MW.Inventory.Lots()[2853] == 1, "the same mail again: once")
-- you craft one: its two bars at their typical price, 1s each
FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 2663)
lots = MW.Inventory.Lots()[2853]
check(#lots == 2 and lots[2].how == "made" and lots[2].each == 200, "the craft: 2 bars, 2s (got " .. tostring(lots[2] and lots[2].each) .. ")")
FireEvent("UNIT_SPELLCAST_SUCCEEDED", "party1", "cast", 2663)
check(#MW.Inventory.Lots()[2853] == 2, "only your crafts")

-- sold: one bracer 2 days ago (47s 50c after the cut), two today (93s 10c), and 10 bars nobody paid for
MAILS = {
  { kind = "buyer", name = "Copper Bracers", bid = 4000, n = 4, daysLeft = 25.5 },
  { name = "Copper Bracers", bid = 5000, cut = 250, n = 1, daysLeft = 27.9 },
  { name = "Copper Bracers", bid = 9800, cut = 490, n = 2, daysLeft = 30 },
  { name = "Copper Bar", bid = 1000, cut = 50, n = 10, daysLeft = 29.5 },
}
readMail()
check(#MW.Inventory.Lots()[2853] == 2, "the purchase still once")
local w = MW.Charts.MyWeek()
-- oldest first: each of the three bracers sold takes one of the four bought at 10s
local profit = (4750 - 1000) + (9310 - 2000)
check(w.n == 13 and w.costed == 3, "13 sold, 3 with a cost (got " .. w.n .. ", " .. w.costed .. ")")
check(w.profit == profit, "profit: 37s 50c and 73s 10c (got " .. tostring(w.profit) .. ")")
local br
for _, it in ipairs(w.items) do if it.name == "Copper Bracers" then br = it end end
check(br and br.profit == profit and br.costed == 3, "the bracers' line")
local bars
for _, it in ipairs(w.items) do if it.name == "Copper Bar" then bars = it end end
check(bars and bars.profit == nil, "the bars: no cost known, no profit")
-- bars made after they sold: not what that sale sold
MW.Inventory.NoteMade(2840, 10, 50)
check(MW.Charts.MyWeek().costed == 3, "made after the sale: not its cost")
MW.Inventory.Lots()[2840] = nil

-- on screen
MW.Charts.ShowMySales()
local seen = {}
for _, fs in ipairs(FONTSTRINGS) do if fs:IsVisible() and fs.text then seen[#seen + 1] = fs.text end end
local all = table.concat(seen, " | ")
check(all:find("; profit " .. MW.Money(profit), 1, true), "the top line has the profit (got " .. all .. ")")
check(all:find(MW.Money(9310 + 4750) .. ", +" .. MW.Money(profit), 1, true), "the bracers: gold, then profit")
check(all:find("Profit " .. MW.Money(profit) .. " on 3 of 13 sold", 1, true), "the sum line")
for _, fs in ipairs(FONTSTRINGS) do
  if fs:IsVisible() and fs.text and fs.text ~= "" and fs.boxW then
    local wd = fs:GetUnboundedStringWidth()
    if wd > fs.boxW + 0.5 then fails = fails + 1 print(("OVERFLOW %q width %.0f > box %d"):format(fs.text, wd, fs.boxW)) end
    if fs.text:find("%.%.%.$") then fails = fails + 1 print("FAIL: cut: " .. fs.text) end
  end
end

-- a fourth sold at a loss: the last bought one at 10s, sold for 4s 75c
MAILS[#MAILS + 1] = { name = "Copper Bracers", bid = 500, cut = 25, n = 1, daysLeft = 30 }
NOW = NOW + 1
SERVER = SERVER + 1
readMail()
w = MW.Charts.MyWeek()
check(w.costed == 4 and w.profit == profit + 475 - 1000, "the fourth takes the last 10s one: a loss (got " .. tostring(w.profit) .. ")")
-- a fifth: the crafted one at 2s
MAILS[#MAILS + 1] = { name = "Copper Bracers", bid = 600, cut = 30, n = 1, daysLeft = 30 }
SERVER = SERVER + 1
readMail()
w = MW.Charts.MyWeek()
check(w.costed == 5 and w.profit == profit + 475 - 1000 + 570 - 200, "the fifth: the one you made, 2s (got " .. tostring(w.profit) .. ")")
-- a sixth: nothing left that it could have been
MAILS[#MAILS + 1] = { name = "Copper Bracers", bid = 700, cut = 35, n = 1, daysLeft = 30 }
SERVER = SERVER + 1
readMail()
w = MW.Charts.MyWeek()
check(w.costed == 5, "the sixth: no cost left to match")
-- the item chart after: its summary line back to the usual colour
MW.Charts.Show(2853)
check(true, "an item's chart opens after")

-- no sales costed: says profit shows from now on
MW.Inventory.Lots()[2853] = nil
MW.Charts.ShowMySales()
seen = {}
for _, fs in ipairs(FONTSTRINGS) do if fs:IsVisible() and fs.text then seen[#seen + 1] = fs.text end end
all = table.concat(seen, " | ")
check(all:find("Profit shows for what you buy or craft from now on.", 1, true), "no costs: says when profit shows")
check(not all:find("; profit", 1, true), "and no profit on the top line")

print(fails == 0 and "SALE PROFIT OK" or ("SALE PROFIT FAILS " .. fails))
