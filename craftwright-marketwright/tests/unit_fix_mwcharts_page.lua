-- An item's page: it opens beside the window that asked at the size and scale it will have, and stays where it is
-- when a view changes its scale; a name that wasn't loaded is filled in when it comes; "List at" never says "0c under
-- the lowest"; the sales bars don't unpack the day's scans for prices nobody reads, and the sales kept per pair of
-- scans go when the pair does.
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[858] = { name = "Lesser Healing Potion", icon = 1, stack = 5, sell = 0 }
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
FireEvent("PLAYER_LOGIN")
Advance(0.1)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local MW = Marketwright
local MC = MW.Charts
local I = MW.I
local copper = true
C_AuctionHouse = { SupportsCopperValues = function() return copper end, MakeItemKey = function(id) return { itemID = id } end,
                   GetItemKeyInfo = function() return { isCommodity = true } end }
local today = MW.Today()
local function At(d) local t = d * 86400 + 12 * 3600 while MW.DayOf(t) > d do t = t - 3600 end while MW.DayOf(t) < d do t = t + 3600 end return t end
local m = I.Market()
for k = 1, 5 do
  MW.NoteDaily("858,100,200,110", At(today - k))
  m.days[today - k] = { h = 10, s = { [858] = 50 } }
end
local NOW = { 80, 300, 88, SERVER - 60, 3 }
MW.Item = function(id) if id == 858 or id == 11590 then return NOW[1], NOW[2], NOW[3], NOW[4], NOW[5] end end
MW.SoldPerDay = function(id) if id == 858 then return 600, 50 end end

---------------------------------------------------------------------------------------------------------------------
-- 1. "List at" when one step under the lowest isn't under it
local function words(p)
  local sell, card, mark
  for _, l in ipairs(MC.PageLines(p)) do if l[1] == "TO SELL" then sell = l[2] end end
  card = MC.Decide(p)[1]
  local line = MC.PriceLine(p)
  for _, mk in ipairs(line and line.marks or {}) do if mk.label:find("^list ") then mark = mk.label end end
  return sell, card, mark
end
copper = false   -- whole silver only: a step is 1s
NOW[1] = 100
local p = MC.Panel(858)
local sell, card, mark = words(p)
check(p.sellAt == 100, "lowest 1s, a step 1s: list at 1s (got " .. tostring(p.sellAt) .. ")")
check(sell == "List at 1s. Matches the lowest.", "the Table's line says it matches (got " .. tostring(sell) .. ")")
check(card[2] == "List at 1s" and card[3]:find("^Matches the lowest%.") and not card[3]:find("under the lowest"),
  "the SELL card too (got " .. tostring(card[3]) .. ")")
check(mark == nil, "no 'list' mark on top of the lowest on the price line (got " .. tostring(mark) .. ")")
NOW[1] = 60
p = MC.Panel(858)
sell, card, mark = words(p)
check(p.sellAt == 100 and sell == "List at 1s. Can't list lower.", "lowest 60c: can't list lower (got " .. tostring(sell) .. ")")
check(card[3]:find("^Can't list lower%.") and not card[3]:find("%-"), "the SELL card too (got " .. tostring(card[3]) .. ")")
check(mark == nil, "no 'list' mark right of the lowest")
NOW[1] = 500
p = MC.Panel(858)
sell, card, mark = words(p)
check(p.sellAt == 400 and not p.sellNotUnder and sell == "List at 4s, 1s under the lowest." and card[3]:find("^1s under the lowest%.")
  and mark == "list 4s", "lowest 5s: a step under, as before (got " .. tostring(sell) .. ")")
copper = true
NOW[1] = 1
p = MC.Panel(858)
sell = words(p)
check(p.sellAt == 1 and sell == "List at 1c. Matches the lowest.", "lowest 1c with copper taken (got " .. tostring(sell) .. ")")
NOW[1] = 80
p = MC.Panel(858)
check(p.sellAt == 79 and not p.sellNotUnder and (words(p)) == "List at 79c, 1c under the lowest.", "lowest 80c: 79c, as before")

---------------------------------------------------------------------------------------------------------------------
-- 2. where the window goes. The game counts a frame's place in the frame's own scale: on screen it is at the place
--    times the scale. The harness's frames have no geometry, so the page's frame gets that much of one here.
MC.Show(858, nil, "week")
local cf = MarketwrightCharts
cf:Hide()
cf.GetScale = function(self) return self.scale or 1 end
cf.GetEffectiveScale = cf.GetScale
local function spot(self)
  local pt = self.points[1]
  if pt and pt[1] == "TOPLEFT" and pt[3] == "BOTTOMLEFT" then return pt[4], pt[5] end
end
cf.GetLeft = function(self) return (spot(self)) end
cf.GetTop = function(self) return select(2, spot(self)) end
local function onScreen() local l, t = spot(cf) return l and l * cf:GetScale(), t and t * cf:GetScale() end
UIParent:SetSize(1600, 500)
UIParent.GetEffectiveScale = function() return 1 end
-- the window that asked: its right edge at 900, its top at 480
local anchor = CreateFrame("Frame", nil, UIParent)
anchor:SetPoint("CENTER")
anchor.GetLeft = function() return 300 end anchor.GetRight = function() return 900 end
anchor.GetBottom = function() return 100 end anchor.GetTop = function() return 480 end
anchor.GetEffectiveScale = function() return 1 end
-- the page before it was a short one at full size
cf:SetHeight(200) cf:SetScale(1)
MC.Show(858, { anchor = anchor }, "week")
local weekScale = cf:GetScale()
check(weekScale < 1, "the week's page is taller than this screen: drawn smaller (scale " .. tostring(weekScale) .. ")")
local x, y = onScreen()
check(x and math.abs(x - 906) < 0.01, "it opens 6 right of the window that asked, at 906 (got " .. tostring(x) .. ")")
check(y and math.abs(y - 480) < 0.01, "its top level with that window's, 480 (got " .. tostring(y) .. ")")
check(y and y - cf:GetHeight() * weekScale >= -0.01, "all of it on the screen")
-- another view, another scale: it stays put
local function switch(mode, why)
  local x0, y0 = onScreen()
  local s0 = cf:GetScale()
  MC.Show(858, { anchor = anchor }, mode)
  local x1, y1 = onScreen()
  check(x1 and math.abs(x1 - x0) < 0.01 and math.abs(y1 - y0) < 0.01, why .. ": the window stays where it is (was "
    .. tostring(x0) .. ", " .. tostring(y0) .. "; now " .. tostring(x1) .. ", " .. tostring(y1) .. ")")
  return s0, cf:GetScale()
end
UIParent:SetSize(1600, 2000)   -- now everything fits: back to full size
local s0, s1 = switch("table", "Week to Table")
check(s0 < 1 and s1 == 1, "the scale changed with the view (" .. tostring(s0) .. " to " .. tostring(s1) .. ")")
UIParent:SetSize(1600, 500)
s0, s1 = switch("week", "Table to Week")
check(s0 == 1 and s1 < 1, "and back (" .. tostring(s0) .. " to " .. tostring(s1) .. ")")
-- dragged somewhere: still there after a view change
cf:ClearAllPoints()
cf:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", 200 / cf:GetScale(), 450 / cf:GetScale())
UIParent:SetSize(1600, 2000)
switch("days", "after a drag")
x, y = onScreen()
check(math.abs(x - 200) < 0.01 and math.abs(y - 450) < 0.01, "where it was dragged to: 200, 450 (got " .. tostring(x) .. ", " .. tostring(y) .. ")")
cf:Hide()
-- opened on the Table: placed the same way
cf:ClearAllPoints()
MC.Show(858, { anchor = anchor }, "table")
x, y = onScreen()
check(x and math.abs(x - 906) < 0.01 and math.abs(y - 480) < 0.01, "opened on the Table: beside the window that asked (got "
  .. tostring(x) .. ", " .. tostring(y) .. ")")
cf:Hide()

---------------------------------------------------------------------------------------------------------------------
-- 3. a name the game hadn't loaded
local raised = 0
cf.Raise = function() raised = raised + 1 end
local asked = {}
C_Item.RequestLoadItemDataByID = function(id) asked[id] = true end
MC.Show(11590, { anchor = anchor }, "table")
check(cf.title:GetText():find("Item 11590", 1, true), "no name yet: the title says so (got " .. tostring(cf.title:GetText()) .. ")")
check(asked[11590], "and the game is asked for it")
cf:ClearAllPoints()
cf:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", 333, 444)
raised = 0
-- another item's name comes: nothing drawn
local shows = 0
local show0 = MC.Show
MC.Show = function(...) shows = shows + 1 return show0(...) end
ITEMS[4000] = { name = "Something Else", icon = 1, stack = 1, sell = 0 }
FireEvent("GET_ITEM_INFO_RECEIVED", 4000, true)
Advance(1)
check(shows == 0, "a name the page wasn't waiting on: not drawn again")
ITEMS[11590] = { name = "Frostwolf Insignia", icon = 1, stack = 1, sell = 0 }
FireEvent("GET_ITEM_INFO_RECEIVED", 11590, true)
FireEvent("GET_ITEM_INFO_RECEIVED", 11590, true)
Advance(1)
check(cf.title:GetText():find("Frostwolf Insignia", 1, true) and not cf.title:GetText():find("11590", 1, true),
  "its name came: the title has it without reopening (got " .. tostring(cf.title:GetText()) .. ")")
check(shows == 1, "drawn again once for the burst (got " .. shows .. ")")
check(raised == 0, "not brought to the front for it")
x, y = spot(cf)
check(x == 333 and y == 444, "nor moved")
check(cf.tableBtn and MC.Shown(), "still open")
MC.Show = show0
-- the view on screen is the one drawn again, and the one the next page opens on is left alone
ITEMS[11590] = nil
MC.Show(11590, { anchor = anchor }, "table")
MC.Show(11590, { anchor = anchor }, "writ")   -- no writ for it: the week's page, the Writ view kept for the next
local pageH = cf:GetHeight()
raised = 0
ITEMS[11590] = { name = "Frostwolf Insignia", icon = 1, stack = 1, sell = 0 }
FireEvent("GET_ITEM_INFO_RECEIVED", 11590, true)
Advance(1)
check(cf.title:GetText():find("Frostwolf Insignia", 1, true) and cf:GetHeight() == pageH, "the week's page drawn again with the name")
check(raised == 0, "nor is the week's page brought to the front for it")
-- closed before the name came: not opened by it
ITEMS[11592] = nil
MC.Show(11592, nil, "table")
cf:Hide()
ITEMS[11592] = { name = "Late Name", icon = 1, stack = 1, sell = 0 }
FireEvent("GET_ITEM_INFO_RECEIVED", 11592, true)
Advance(1)
check(not MC.Shown(), "a closed page isn't opened by a name coming")
-- Your sales: a vendor sale saved before its name was known
MW.Inventory.NoteVendorSale(11591, 2, 500)
local w = MC.MyWeek()
check(w and w.items[1] and w.items[1].name == "item 11591", "saved without a name (got " .. tostring(w and w.items[1] and w.items[1].name) .. ")")
ITEMS[11591] = { name = "Tarnished Ring", icon = 1, stack = 1, sell = 250 }
MW.Inventory.NoteVendorSale(11591, 1, 250)
w = MC.MyWeek()
check(#w.items == 1 and w.items[1].name == "Tarnished Ring" and w.items[1].n == 3,
  "the name is known now: one line under its name (got " .. #w.items .. " lines, " .. tostring(w.items[1].name) .. ")")

---------------------------------------------------------------------------------------------------------------------
-- 4. the sales bars without the Forge: no prices worked out for them; a pair's sales forgotten with the pair
local unpacked = {}
local unpack0 = I.Unpack
I.Unpack = function(enc, data) unpacked[#unpacked + 1] = data return unpack0(enc, data) end
m.intra = {}
for k = 1, 5 do
  local enc, data = I.Pack("858,80,300,88\n")
  m.intra[k] = { t = SERVER - k * 3600, enc = enc, data = data }
end
local function count(of) local n = 0 for _, d in ipairs(unpacked) do if of[d] then n = n + 1 end end return n end
local scans = {}
for _, e in ipairs(m.intra) do scans[e.data] = true end
local b = MC.Blocks(858, { block = MC.BLOCK3, blocks = MC.BLOCKS3, noPrices = true })
check(#b.blocks == MC.BLOCKS3 and b.prices == nil and #unpacked == 0, "blocks without prices: no scan unpacked (got " .. #unpacked .. ")")
unpacked = {}
b = MC.Blocks(858, { block = MC.BLOCK3, blocks = MC.BLOCKS3 })
check(b.prices and #b.prices == 5 and count(scans) == 5, "with prices, as before: every scan")
unpacked = {}
MW.ForgeSeries = nil
MC.Show(858, nil, "week")
check(count(scans) == 0, "the week's page reads no prices out of the day's scans for its 3-hour bars (got " .. count(scans) .. ")")
cf:Hide()
-- pairs
m.pairs = m.pairs or {}
local enc, data = I.Pack("858,7\n")
local pair = { a = SERVER - 7200, b = SERVER - 3600, enc = enc, data = data }
local isPair = { [data] = true }
local soldText = I.SoldFromText
local parsed = 0
I.SoldFromText = function(text) parsed = parsed + 1 return soldText(text) end
m.pairs.me = pair
local opts = { noPrices = true }
MC.Blocks(858, opts) MC.Blocks(858, opts)
check(parsed == 1, "a pair's sales are read once while it's kept (got " .. parsed .. ")")
m.pairs.me = nil
MC.Blocks(858, opts)
m.pairs.me = pair
MC.Blocks(858, opts)
check(parsed == 2, "gone and back: read again, so what was kept for it had gone with it (got " .. parsed .. ")")
I.Unpack, I.SoldFromText = unpack0, soldText

print(fails == 0 and "FIX MWCHARTS PAGE OK" or (fails .. " FIX MWCHARTS PAGE FAILURES"))
