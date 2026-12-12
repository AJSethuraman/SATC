-- The item page's own "usual" (owner's pick of 11 Dec 2026): the middle of the days' lowest before today, so today's
-- price doesn't bend the yardstick it's judged by; called "usual lowest" on the page (the tooltip's "usually" is
-- another figure); and card 2 says "Not now" on an item card 3 calls bought out.
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[858] = { name = "Lesser Healing Potion", icon = 1, stack = 5, sell = 25 }
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
FireEvent("PLAYER_LOGIN")
Advance(0.1)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local MW = Marketwright
local MC = MW.Charts
C_AuctionHouse = { SupportsCopperValues = function() return true end, MakeItemKey = function(id) return { itemID = id } end,
                   GetItemKeyInfo = function() return { isCommodity = true } end }
local today = MW.Today()
local function At(d) local t = d * 86400 + 12 * 3600 while MW.DayOf(t) > d do t = t - 3600 end while MW.DayOf(t) < d do t = t + 3600 end return t end
local NOW = { 40, 300, 44, SERVER - 60, 3 }
MW.Item = function(id) if id == 858 then return NOW[1], NOW[2], NOW[3], NOW[4], NOW[5] end end
MW.SoldPerDay = function(id) if id == 858 then return 600, 50 end end
MW.History.Reset = function() return nil end

-- yesterday 1s, today 40c: one day before today is too few to judge by
MW.NoteDaily("858,100,200,110", At(today - 1))
MW.NoteDaily("858,40,200,44", At(today))
local p = MC.Panel(858)
check(p.usual == nil and p.verdict == nil, "yesterday and today: no usual yet, today isn't its own yardstick (got " .. tostring(p.usual) .. ")")
local cards = MC.PageLines(p)
check(cards[1][2] == "Lowest 40c.", "the price, no verdict (got " .. tostring(cards[1][2]) .. ")")
check(p.rangeLo == 40 and p.rangeHi == 100, "its range still takes today in")
MC.Show(858, nil, "week")
check(MC.cards[2][2] == "Can't tell yet" and MC.cards[2][3] == "Needs 2 days before today. You have 1.", "card 2: can't tell, the days counted before today (got "
  .. tostring(MC.cards[2][3]) .. ")")

-- 2 days ago 1s 10c too: usual lowest 1s 5c, the middle of the two before today (with today it was 1s)
MW.NoteDaily("858,110,200,120", At(today - 2))
p = MC.Panel(858)
check(p.usual == 105, "usual lowest: the days before today (got " .. tostring(p.usual) .. ")")
check(p.verdict == "cheap" and math.abs(p.off - (40 / 105 - 1)) < 1e-9, "40c against 1s 5c: cheap")
local lines = MC.PageLines(p)
check(lines[1][2] == "Lowest 40c: cheap, 62% under its usual lowest 1s 5c.", "called usual lowest (got " .. tostring(lines[1][2]) .. ")")

-- the cards: card 2 buy now, card 3 cheap; then bought out: card 2 not now
MC.Show(858, nil, "week")
cards = MC.cards
check(cards[2][2] == "Buy now" and cards[2][3] == "Lowest 40c, under its usual lowest 1s 5c less the cut.", "card 2: buy now (got "
  .. tostring(cards[2][2]) .. " / " .. tostring(cards[2][3]) .. ")")
check(cards[3][2] == "Cheap" and cards[3][3] == "62% under its usual lowest 1s 5c.", "card 3: cheap (got " .. tostring(cards[3][3]) .. ")")
MW.History.Reset = function(id) if id == 858 then return { t = SERVER - 120, gone = 200, from = 38 } end end
MC.Show(858, nil, "week")
cards = MC.cards
check(cards[3][2] == "Bought out", "card 3: bought out")
check(cards[2][2] == "Not now" and cards[2][3] == "Bought out 2 min ago. The price may not hold.", "card 2: not now, and why (got "
  .. tostring(cards[2][2]) .. " / " .. tostring(cards[2][3]) .. ")")
-- every line fits its box
for _, fs in ipairs(FONTSTRINGS) do
  if fs:IsVisible() and fs.text and fs.boxW and fs:GetUnboundedStringWidth() > fs.boxW + 0.5 then
    fails = fails + 1 print(("OVERFLOW %q"):format(fs.text))
  end
end

print(fails == 0 and "MW PAGE USUAL OK" or ("MW PAGE USUAL FAILS " .. fails))
