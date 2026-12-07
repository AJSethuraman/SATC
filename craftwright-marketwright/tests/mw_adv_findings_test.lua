-- Marketwright: the adversarial pass of 6 Dec 2026. A reviewer wrote these as failing tests against addons-release
-- 7c6f9ece (Marketwright 1.1.2) without changing source; each was then fixed, and they're here so nothing puts the
-- bug back.
--
--   python run_tests.py mw_adv_findings_test.lua
--
-- One block a finding: what's expected and why, then the test. A failed check prints
--   FAIL: [finding] what it expects (what it got)
-- and each finding ends with one line, FINDING <name>: GREEN (all passed), RED (a check failed) or BROKEN (the
-- test's own setup didn't hold, which proves nothing either way).
--
-- Every finding starts from a fresh fake client (tests/stubs.lua loaded again) and a fresh copy of the add-on.

local write = io.write
local FILES = { "Marketwright.lua", "Restore.lua", "Errors.lua", "Kit.lua", "AH.lua", "Inventory.lua", "Sync.lua",
                "Record.lua", "Demand.lua", "Flips.lua", "Recipes.lua", "Crafters.lua", "History.lua", "Repair.lua",
                "Charts.lua", "Index.lua", "FlipsPanel.lua", "Settings.lua" }

local HANDLER, SENT, WIRE

-- A fresh client and add-on. opts.pre() runs after the stubs and before the add-on's files; opts.sync = "real" leaves
-- guild sync as it is (what goes down the channel is in WIRE), otherwise what Record and the others hand to sync is
-- kept in SENT and their readers in HANDLER, as tests/mw_record_test.lua does.
local function Fresh(opts)
  opts = opts or {}
  Marketwright, MarketwrightDB, MarketwrightBrain, Craftwright = nil, nil, nil, nil
  dofile(TEST_ROOT .. "/stubs.lua")
  print = function(...)   -- chat lines are kept in PRINTS, not written out
    local t = {}
    for i = 1, select("#", ...) do t[#t + 1] = tostring(select(i, ...)) end
    PRINTS[#PRINTS + 1] = table.concat(t, " ")
  end
  HANDLER, SENT, WIRE = {}, {}, {}
  C_ChatInfo = { RegisterAddonMessagePrefix = function() return true end,
                 SendAddonMessage = function(_, msg) WIRE[#WIRE + 1] = msg return 0 end }
  local guild = opts.guild
  function IsInGuild() return guild and true or false end
  C_EncodingUtil = { CompressString = function(s) return s end, EncodeBase64 = function(s) return s end,
                     DecodeBase64 = function(s) return s end, DecompressString = function(s) return s end }
  C_AuctionHouse = C_AuctionHouse or {}
  C_AuctionHouse.GetItemKeyInfo = function() return { isCommodity = true } end
  if opts.pre then opts.pre() end
  for _, f in ipairs(FILES) do assert(loadfile(MW_ROOT .. "/" .. f))("Marketwright", {}) end
  local MW = Marketwright
  if opts.sync ~= "real" then
    local register = MW.Sync.Register
    MW.Sync.Register = function(kind, fn) HANDLER[kind] = fn return register(kind, fn) end
    MW.Sync.Send = function(kind, key, make) SENT[#SENT + 1] = { kind = kind, key = key, text = make(), urgent = true } end
    MW.Sync.SendLater = function(kind, key, make) SENT[#SENT + 1] = { kind = kind, key = key, text = make() } end
    MW.Sync.On = function() return true end
  end
  FireEvent("ADDON_LOADED", "Marketwright")
  MarketwrightDB.autoScan = false
  FireEvent("PLAYER_LOGIN")
  Advance(0.1)
  return MW
end

-- The market window's world: the game's item types, the Forge's figures, Craftwright's book.
local TODAY = 20794
local KIND, FORGE
local function Item(id, name, class, itemType, subType, equip, stack)
  ITEMS[id] = name and { name = name, icon = 1, stack = stack or 20, sell = 1 } or nil
  KIND[id] = { class, itemType, subType, equip or "" }
end
-- usual, sold a day, listed now, yesterday's price and listed, today's price and listed
local function Forge(id, usual, sold, listed, py, ly, pt, lt)
  FORGE[id] = { sold = sold, hrs = 20, usual = usual, udays = 2, typ = pt, low = pt, listed = listed,
                d = (TODAY - 1) .. ":" .. py .. ":" .. ly .. "," .. TODAY .. ":" .. pt .. ":" .. lt }
end
local function Market(opts)
  local MW = Fresh(opts)
  KIND, FORGE = {}, {}
  C_Item.GetItemInfoInstant = function(id)
    local k = KIND[id]
    if not k then return nil end
    return id, k[2], k[3], k[4], 1, k[1], 0
  end
  MW.ForgeItems = function() return FORGE end
  MW.Brain = { at = SERVER - 3600, scans = 100, days = 2 }
  return MW, MW.Index
end
local function clean(s) return (tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
local function cutTexts()
  local cut = {}
  for _, fs in ipairs(FONTSTRINGS) do
    if fs:IsVisible() and fs.text and clean(fs.text):find("%.%.%.$") then cut[#cut + 1] = clean(fs.text) end
  end
  return cut
end

local findings = {}
local function Finding(name, fn) findings[#findings + 1] = { name, fn } end

---------------------------------------------------------------------------------------------------------------------
-- 1. A price exactly 3% off yesterday's is called a move.
--
-- Index.lua: "Confirmed: price up more than 3%", the card's "Within 3% of yesterday: no signal.", the footer's "Adv /
-- Dec: over 3% either way". Pct is 100 * (a / b - 1), and in the game's numbers 100 * (10300 / 10000 - 1) is
-- 3.0000000000000027, which is > 3. So a good at exactly +3% (1g to 1g 3s) gets a signal, counts as an advancer and
-- is listed under Divergences, while its own row reads "+3%" beside a good at +2.9% that also reads "+3%" and has
-- none. The same at exactly -3%, and at supply exactly +10% (100 * (110 / 100 - 1) is 10.000000000000009), which
-- turns a Markdown into Oversupplied.
--
-- Expected: exactly 3% is within 3%: no signal, not an advancer or decliner; supply exactly 10% up hasn't moved.
Finding("exactly_3_percent_is_called_a_move", function(check)
  local MW, X = Market()
  Item(1001, "Up Three", 7, "Trade Goods", "Herb")
  Item(1002, "Down Three", 7, "Trade Goods", "Herb")
  Item(1003, "Down Five", 7, "Trade Goods", "Cloth")
  Forge(1001, 10000, 100, 100, 10000, 100, 10300, 100)   -- 1g to 1g 3s: exactly +3%
  Forge(1002, 10000, 100, 100, 10000, 100, 9700, 100)    -- exactly -3%
  Forge(1003, 10000, 100, 110, 10000, 100, 9500, 110)    -- -5%, supply 100 to 110: exactly +10%
  local d = X.Compute()
  if not (d and d.byId[1001] and d.byId[1002] and d.byId[1003]) then error("setup: the three goods aren't in the market") end
  check(d.byId[1001].why == nil, "a good exactly 3% up has no signal, 'within 3%' (got " .. tostring(d.byId[1001].why) .. ", p = " .. ("%.17g"):format(d.byId[1001].p) .. ")")
  check(d.byId[1002].why == nil, "a good exactly 3% down has no signal (got " .. tostring(d.byId[1002].why) .. ")")
  local herb
  for _, s in ipairs(d.sectors) do if s.name == "Herb" then herb = s end end
  check(herb and herb.adv == 0 and herb.dec == 0, "its sector counts no advancer or decliner 'over 3% either way' (got " .. tostring(herb and herb.adv) .. " / " .. tostring(herb and herb.dec) .. ")")
  check(d.byId[1003].why == "Markdown", "price down with supply up exactly 10% (not 'more than 10%') is a Markdown (got " .. tostring(d.byId[1003].why) .. ")")
end)

---------------------------------------------------------------------------------------------------------------------
-- 2. A good that sold out today still shows yesterday's supply as "listed now", and isn't in Short supply.
--
-- The Forge's `listed` is "how many were listed in the newest full scan that HAD the item" (docs/forge-link.md), and
-- its days only have a day the item was in a scan (forge/export.py, supply). So for an item in none of today's
-- scans (bought out, the shortest supply there is) the brain still says listed = 3000, from yesterday. Index.lua
-- knows which day is today (c.today, the Forge's newest) and that this item has no entry for it, and still uses
-- that 3000 as listed now: 3000 against 5,000 a day is 14 hours, so the Short supply chip, the Movers' short
-- supply box ("3000 up, 5000 sell a day") and the Chains' "Best spreads" all leave it out, on the day it matters.
--
-- Expected: an item the Forge's scans didn't have today is not shown with yesterday's count as what's up now; a
-- busy good with none listed today is short supply (or, at the least, its supply is unknown, not yesterday's).
Finding("sold_out_today_shows_yesterdays_supply", function(check)
  local MW, X = Market()
  Item(14047, "Runecloth", 7, "Trade Goods", "Cloth")
  Item(4338, "Mageweave Cloth", 7, "Trade Goods", "Cloth")
  Forge(4338, 1000, 1000, 500, 1000, 500, 1000, 500)   -- in today's scans: this is what makes today "today"
  -- Runecloth: 5,000 sell a day; 3,000 listed yesterday, and in no scan today (the brain's listed is yesterday's)
  FORGE[14047] = { sold = 5000, hrs = 20, usual = 2000, udays = 9, typ = 2000, low = 2000, listed = 3000,
                   d = (TODAY - 2) .. ":2000:3100," .. (TODAY - 1) .. ":2000:3000" }
  local d = X.Compute()
  if not (d and d.today == TODAY) then error("setup: today isn't the Forge's newest day") end
  local g = d.byId[14047]
  check(g == nil or g.listed == nil or g.listed == 0,
    "Runecloth, in none of today's scans, isn't given yesterday's 3000 as listed now (got listed " .. tostring(g and g.listed) .. ", supply " .. tostring(g and g.cover and X.Span(g.cover)) .. ")")
  local short = false
  for _, x in ipairs(d.goods) do if x.id == 14047 and x.cover and x.cover < X.SHORT then short = true end end
  check(short or g == nil or g.cover == nil, "a good selling 5,000 a day with none in today's scans is short supply, or its supply unknown: not 14 hours of it")
end)

---------------------------------------------------------------------------------------------------------------------
-- 3. Two recipes for the same item: the one kept is the bigger spread a craft, not the better one.
--
-- X.Chains keeps one chain an item: `if not b or ch.gap > b.gap`. gap is the spread of one whole craft, and crafts
-- make different numbers (Craftwright's book has r.makes, and counts a range as its middle). A recipe that makes 5
-- for a spread of 1g a craft (20s each) beats one that makes 1 for a spread of 60s, though each one made by the
-- second earns three times as much. The chain shown, its "gold a day" (gap * sold / makes) and its verdict are the
-- worse recipe's: 20g a day where the other gives 60g.
--
-- Expected: the chain kept for an item is the recipe that earns the most for each one made (the most gold a day).
Finding("chain_keeps_the_worse_of_two_recipes", function(check)
  local MW, X = Market()
  Item(2001, "Smoked Thing", 0, "Consumable", "Food & Drink")
  Item(2002, "Raw Thing", 7, "Trade Goods", "Meat")
  Item(2003, "Spice", 7, "Trade Goods", "Other")
  Forge(2001, 10000, 100, 50, 10000, 50, 10000, 50)   -- sells for 1g, 100 a day
  Forge(2002, 4000, 500, 500, 4000, 500, 4000, 500)   -- 40s
  Forge(2003, 8000, 500, 500, 8000, 500, 8000, 500)   -- 80s
  Craftwright = { Book = { Known = {
    Skills = function() return { "Cooking" } end,
    Recipes = function() return {
      { spell = 1, item = 2001, makes = 5, reagents = { 2003, 5 } },   -- 5 for 5 spice: out 5g, in 4g, spread 1g a craft, 20s each
      { spell = 2, item = 2001, makes = 1, reagents = { 2002, 1 } },   -- 1 for 1 raw: out 1g, in 40s, spread 60s each
    } end,
  } } }
  local d = X.Compute()
  local ch = d and d.chainOf and d.chainOf[2001]
  if not ch then error("setup: no chain for the item") end
  check(ch.spell == 2, "the recipe kept earns the most for each one made: 60s each, not 20s each (got spell " .. tostring(ch.spell) .. ", " .. tostring(ch.gap / ch.made) .. "c each)")
  check(ch.aday == 600000, "gold a day is the best recipe's, 60s x 100 a day = 60g (got " .. tostring(ch.aday / 10000) .. "g)")
end)

---------------------------------------------------------------------------------------------------------------------
-- 4. A chain with more than six materials: the card's materials don't add up to its "In".
--
-- The chain card has six material lines (`for i = 1, 6 do cd.mats[i] = Line(0) end`); the cost, the spread and the
-- list's "In" count every reagent. With seven, the seventh is in the money and not on the card, with nothing saying
-- one is left out: "what each material costs" (the tooltip's words) shows six costs that sum to less than "In".
--
-- Expected: the costs on the card add up to the chain's cost in (every material shown, or the rest said).
Finding("chain_card_drops_the_seventh_material", function(check)
  local MW, X = Market()
  Item(3000, "Gizmo", 7, "Trade Goods", "Devices")
  Forge(3000, 500000, 50, 40, 500000, 40, 500000, 40)
  local reagents = {}
  for i = 1, 7 do
    Item(3000 + i, "Part " .. string.char(64 + i), 7, "Trade Goods", "Parts")
    Forge(3000 + i, 10000 * i, 100, 100, 10000 * i, 100, 10000 * i, 100)
    reagents[#reagents + 1] = 3000 + i
    reagents[#reagents + 1] = 1
  end
  Craftwright = { Book = { Known = { Skills = function() return { "Engineering" } end,
    Recipes = function() return { { spell = 9, item = 3000, makes = 1, reagents = reagents } } end } } }
  X.st.chains.q, X.st.chains.picked = nil, 3000
  X.Show("chains")
  local cp = X.Frame().panels.chains
  local ch = X.last and X.last.chainOf[3000]
  if not (ch and cp.card:IsVisible()) then error("setup: the chain's card isn't open") end
  if ch.cin ~= 280000 then error("setup: the chain's cost isn't 1g + 2g + ... + 7g = 28g") end
  local shown, names, seventh = 0, {}, false
  for _, b in ipairs(cp.card.mats) do
    if b:IsShown() then
      shown = shown + 1
      names[#names + 1] = b.cells.name.text .. " " .. b.cells.cost.text
      if b.cells.name.text:find("Part G", 1, true) then seventh = true end
    end
  end
  check(seventh, "all 7 materials of a 28g craft are on its card (got " .. shown .. ": " .. table.concat(names, ", ") .. "; the 7g one is in the cost and not shown)")
end)

---------------------------------------------------------------------------------------------------------------------
-- 5. Real names don't fit: the Movers' Good column and the Chains' materials line are cut with "...".
--
-- The owner's standing rule (README, guild-addons/CLAUDE.md): "Text must fit inside its button or box", "Text
-- shrinks to fit before it is ever cut", and tests/mw_index_test.lua checks "nothing cut short" on each screen. Its
-- goods are all short ("Major Mana Potion", "2 Purple Lotus, Crystal Vial"). The Movers' name column is what's left
-- of 576 after five fixed columns: 154 wide. The Chains' is 172, and its second line lists every material.
--   Movers:  "Greater Arcane Protection Potion" (a real potion, the top gainer here) is cut.
--   Chains:  Flask of the Titans' "30 Gromsblood, 10 Stonescale Eel, Black Lotus, Crystal Vial" is cut.
--
-- Expected: nothing on either screen ends in "...".
Finding("real_names_are_cut_on_movers_and_chains", function(check)
  local MW, X = Market()
  Item(13461, "Greater Arcane Protection Potion", 0, "Consumable", "Potion")
  Item(13510, "Flask of the Titans", 0, "Consumable", "Flask")
  Item(8846, "Gromsblood", 7, "Trade Goods", "Herb")
  Item(13422, "Stonescale Eel", 7, "Trade Goods", "Meat")
  Item(13468, "Black Lotus", 7, "Trade Goods", "Herb")
  Item(8925, "Crystal Vial", 7, "Trade Goods", "Other")
  Forge(13461, 30000, 200, 60, 30000, 60, 33000, 60)
  Forge(13510, 2000000, 40, 30, 2000000, 30, 2000000, 30)
  Forge(8846, 5000, 800, 900, 5000, 900, 5000, 900)
  Forge(13422, 8000, 400, 300, 8000, 300, 8000, 300)
  Forge(13468, 900000, 30, 12, 900000, 12, 900000, 12)
  Craftwright = { Book = { Known = { Skills = function() return { "Alchemy" } end,
    Recipes = function() return { { spell = 17635, item = 13510, makes = 1, reagents = { 8846, 30, 13422, 10, 13468, 1, 8925, 1 } } } end } },
    Vendor = function(id) if id == 8925 then return 500 end end }
  X.Show("movers")
  local mp = X.Frame().panels.movers
  if not (mp:IsVisible() and mp.list.rows[1]:IsShown()) then error("setup: no mover listed") end
  local cut = cutTexts()
  check(#cut == 0, "nothing cut short on Movers with Greater Arcane Protection Potion the top gainer (got " .. table.concat(cut, " / ") .. ")")
  X.st.chains.q = nil
  X.Show("chains")
  local cp = X.Frame().panels.chains
  if not (cp:IsVisible() and cp.list.rows[1]:IsShown()) then error("setup: no chain listed") end
  cut = cutTexts()
  check(#cut == 0, "nothing cut short on Chains with Flask of the Titans listed (got " .. table.concat(cut, " / ") .. ")")
end)

---------------------------------------------------------------------------------------------------------------------
-- 6. A spread whose product the game hasn't named yet is shown as "Goes into" and nothing.
--
-- CardOf: `local out = e and (e[1] == "Goes into" and ItemName(e[2].id) or "") or nil`, then `if e and out`. The
-- `or ""` is there for "Crafting it yourself" (no name wanted), but `A and nil or ""` is "" too: a product with no
-- name yet gives out = "", which passes, and the line reads "Goes into" with nothing after it. Everywhere else in
-- the window an unnamed item is left out until its name comes (Named, MadeName).
--
-- Expected: the line names what it goes into, or isn't shown until it can.
Finding("goes_into_nothing", function(check)
  local MW, X = Market()
  Item(8831, "Purple Lotus", 7, "Trade Goods", "Herb")
  Item(13444, nil, 0, "Consumable", "Potion")   -- Major Mana Potion: the game hasn't loaded its name yet
  Forge(8831, 5000, 100, 50, 5000, 80, 6000, 50)
  Forge(13444, 30000, 200, 38, 30000, 60, 33000, 40)
  Craftwright = { Book = { Known = { Skills = function() return { "Alchemy" } end,
    Recipes = function() return { { spell = 17580, item = 13444, makes = 1, reagents = { 8831, 2 } } } end } } }
  X.Show("sectors")
  local sp = X.Frame().panels.sectors
  X.st.sectors.item = 8831
  X.Draw()
  if not sp.card:IsVisible() then error("setup: Purple Lotus's card isn't open") end
  if not (X.last.chainOf[13444]) then error("setup: no chain for the potion") end
  local b = sp.card.spreads[1]
  check(not b:IsShown() or (b.what.text ~= "Goes into" and b.what.text:find("^Goes into %S")),
    "the card's spread says what the lotus goes into, or waits for the name (got '" .. tostring(b.what.text) .. "')")
end)

---------------------------------------------------------------------------------------------------------------------
-- 7. With no figures for yesterday, every good says "Within 3% of yesterday: no signal."
--
-- A day nobody ran a full scan has no entry in the Forge's days (forge/export.py: a day is only there if a scan
-- was). Today against a missing yesterday: g.was is nil, g.p is nil, the row's change reads "-". That's "can't
-- tell". But the card, the row's tooltip and the Movers' tooltip all say `g.why and X.SAY[g.why] or "Within 3% of
-- yesterday: no signal."`: a price that went from 1g the day before yesterday to 2g today is said to be within 3% of
-- a yesterday nobody saw.
--
-- Expected: with no price for yesterday the card doesn't say the price is within 3% of it.
Finding("no_yesterday_reads_as_within_3_percent", function(check)
  local MW, X = Market()
  Item(8831, "Purple Lotus", 7, "Trade Goods", "Herb")
  FORGE[8831] = { sold = 100, hrs = 20, usual = 10000, udays = 9, typ = 20000, low = 20000, listed = 50,
                  d = (TODAY - 2) .. ":10000:80," .. TODAY .. ":20000:50" }   -- no scans yesterday
  X.Show("sectors")
  local sp = X.Frame().panels.sectors
  local g = X.last and X.last.byId[8831]
  if not g then error("setup: the good isn't in the market") end
  if g.p ~= nil then error("setup: it has a change since yesterday") end
  X.st.sectors.item = 8831
  X.Draw()
  if not sp.card:IsVisible() then error("setup: the card isn't open") end
  check(not sp.card.say.text:find("Within 3%% of yesterday"), "a good with no price for yesterday (1g two days ago, 2g today) isn't said to be within 3% of yesterday (got '" .. sp.card.say.text .. "', change '" .. clean(sp.card.stats[1].value.text) .. "')")
end)

---------------------------------------------------------------------------------------------------------------------
-- 8. A scan held on one character is never dropped once you're on another: it's sent again every 10 minutes, and
--    nothing held after it ever goes.
--
-- MarketwrightDB.held is the account's (## SavedVariables), and each held scan's text names who scanned (MW.Me()
-- then). Record.SendHeld sends held[1]; the collector answers "got it" with THAT name and the scan's time
-- (GotHeld: f[5], then Ack(by, t)); GotAck drops the scan only `if name == MW.Me() or name == Short(MW.Me())`, the
-- character played NOW. So a scan held on your bank alt (the one parked at the auction house) and sent from your
-- main is acknowledged to the alt's name, which the main ignores. held[1] stays, `sending` is cleared by the
-- collector's next "I collect" (every 10 minutes), and the same scan, about 300 messages, goes again, for ever;
-- held[2..10] wait behind it. tests/mw_record_test.lua only ever acknowledges with MW.Me() of the character that
-- scanned.
--
-- Expected: the collector's "got it" for a scan this copy holds drops it, whichever of your characters scanned it.
Finding("held_scan_from_another_character_is_never_dropped", function(check)
  local who = "Bank Alt"
  local MW = Fresh({ guild = true, pre = function() function UnitName() return who end end })
  local R = MW.Record
  if R.Collector() then error("setup: this copy shouldn't be a collector") end
  local key = MW.MarketKey()
  -- the alt scans; no collector is on, so it's held
  local m = MW.I.Market()
  m.items, m.scanAt, m.auctions, m.itemCount = "2589,50,400,55", 7001, 10, 1
  R.Scanned(m)
  if not (MarketwrightDB.held and #MarketwrightDB.held == 1) then error("setup: the alt's scan isn't held") end
  -- log in on the main (the saved file is the account's; what the session knew is gone)
  who = "Jesus Macy"
  R.Reset()
  m.items, m.scanAt = "2589,51,400,55", 7002
  R.Scanned(m)
  if #MarketwrightDB.held ~= 2 then error("setup: the main's scan isn't held too") end
  HANDLER.K("Boss", key)
  local X = {}
  for _, x in ipairs(SENT) do if x.kind == "X" then X[#X + 1] = x end end
  if not (#X == 1 and X[1].text:find("\t7001\t")) then error("setup: the oldest held scan wasn't sent") end
  -- the collector's answer, as Record.GotHeld and Ack make it: the name in the scan's own header, and its time
  local by = select(5, X[1].text:match("^([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\n]*)"))
  HANDLER.x("Boss", by .. "\t7001")
  check(#MarketwrightDB.held == 1 and MarketwrightDB.held[1].t == 7002,
    "the collector has the alt's scan (it said so, to '" .. by .. "'), so it's dropped from what's held (still held: " .. #MarketwrightDB.held .. ", first " .. tostring(MarketwrightDB.held[1] and MarketwrightDB.held[1].t) .. ")")
  -- ten minutes on, the collector says it collects again
  Advance(R.ANNOUNCE)
  HANDLER.K("Boss", key)
  local again = 0
  for _, x in ipairs(SENT) do if x.kind == "X" and x.text:find("\t7001\t") then again = again + 1 end end
  check(again == 1, "a scan the collector said it has isn't sent a second time (sent " .. again .. " times)")
end)

---------------------------------------------------------------------------------------------------------------------
-- 9. After the house's list shrinks by more than a tenth, no sweep is whole again until you reload.
--
-- Record.lua, Write: `if whole and wholeN and n < wholeN * Record.SWEEP_SHORT then whole = false end`, and wholeN is
-- set only by a whole sweep. It's there for a sweep that ended on page 1 of 62. But the list does shrink: wholeN is
-- kept all session, across visits (2 pm, 7,000 items; back at 3 am, 6,000). From then on every sweep that reaches
-- the end of the list is under 90% of a number that can no longer change, so each is a `part` sweep: nothing is
-- ever called gone again, and the Forge goes on holding prices for items that left the house hours ago.
-- tests/mw_record_test.lua has one short sweep and then one back at full size, never two short ones running.
--
-- Expected: sweeps that keep ending at the same smaller size are the list's size now: by the third, a whole sweep,
-- with what's gone marked gone.
Finding("sweeps_stay_part_for_ever_once_the_list_shrinks", function(check)
  local MW = Fresh({ pre = function() MarketwrightBrain = { v = 1, collector = true } end })
  local R = MW.Record
  if not R.Collector() then error("setup: not a collector") end
  FireEvent("AUCTION_HOUSE_SHOW")
  local sweeping
  MW.AH.Sweeping = function() return sweeping end
  MW.AH.LastSweep = function() return GetTime(), 40, 3, 3 end
  local function sweep(at, n)
    sweeping = at
    local page = {}
    for i = 1, n do page[i] = { itemKey = { itemID = 20000 + i, itemLevel = 0, itemSuffix = 0 }, minPrice = 10, totalQuantity = 5 } end
    MW.NoteBrowse(page)
    sweeping = nil
    R.Swept(40, n)
  end
  local function last()
    local b = MarketwrightDB.outbox.b[#MarketwrightDB.outbox.b]
    local text = MW.I.Unpack(b.enc, b.data)
    return text:match("^[^\n]*"), text
  end
  sweep(100, 10)
  local head = last()
  if not head:find("\tfull\t") then error("setup: the first sweep isn't a full one (" .. head .. ")") end
  sweep(200, 8) sweep(300, 8) sweep(400, 8)   -- two of the ten sold out; three sweeps running reach the end at 8
  head = last()
  check(not head:find("\tpart\t"), "the third sweep running to end at 8 items is a whole sweep, not one that 'stopped part way' (got " .. head:gsub("\t", " ") .. ")")
  local all = {}
  for _, b in ipairs(MarketwrightDB.outbox.b) do if b.k == "w" then all[#all + 1] = MW.I.Unpack(b.enc, b.data) end end
  check(table.concat(all, "\n"):find("\n20009,0,0", 1, true) ~= nil, "the two items gone from the list are recorded as gone in one of the three sweeps since")
end)

---------------------------------------------------------------------------------------------------------------------
-- 10. A guildmate's scan dated in the future is turned away, but only after your own prices waiting to go were
--     dropped for it.
--
-- Sync.lua, GotSnapshot: heard.snapshot is raised and `Drop(...)` takes your own waiting prices out of the queue
-- ("guildmates have this one now"), and only then `if scanAt > I.Now() + 300 then return end` turns the scan away.
-- So a scan stamped ahead of the server's clock is not used, and what it displaced (your real scan, part sent) is
-- gone too: nobody gets either. The guard fires; what ran before it isn't undone.
--
-- Expected: a scan that's turned away leaves what was waiting to go as it was.
Finding("a_refused_future_scan_still_drops_your_prices", function(check)
  local MW = Fresh({ guild = true, sync = "real" })
  local key = MW.MarketKey()
  local function Recv(from, id, body) FireEvent("CHAT_MSG_ADDON", "Marketwright1", id .. ":1:1:" .. body, "GUILD", from) end
  Recv("Bob Builder", 1, "H" .. key .. "\t0\t1\n")   -- Bob's on: there's someone to send to
  local m = MW.I.Market()
  local lines = {}
  for i = 1, 3000 do lines[i] = (10000 + i) .. ",50,400,55" end
  m.items, m.scanAt, m.auctions, m.itemCount, m.from = table.concat(lines, "\n"), SERVER - 60, 3000, 3000, MW.Me()
  MW.Sync.Scanned(nil)
  local waiting = MW.Sync.Busy()
  if waiting < 100 then error("setup: our prices aren't waiting to go (" .. waiting .. " messages)") end
  Recv("Bob Builder", 2, "S" .. table.concat({ key, SERVER + 86400, 1, 1, "Bob Builder" }, "\t") .. "\n2589,1,1,1")
  if m.scanAt ~= SERVER - 60 then error("setup: the future scan was taken") end
  check(MW.Sync.Busy() >= waiting, "a scan dated tomorrow is turned away and our " .. waiting .. " messages of prices still go (left waiting: " .. MW.Sync.Busy() .. ")")
end)

---------------------------------------------------------------------------------------------------------------------
-- 11. A week sold at a loss: Your sales shows the wrong amount.
--
-- MW.Money is written for amounts of 0 or more: floor(c / 10000), floor(c / 100) % 100, c % 100. Charts.lua's Your
-- sales hands it the week's profit as it is ("; profit " .. MW.Money(w.profit), "Profit " .. MW.Money(w.profit),
-- and each item's ", " .. MW.Money(it.profit)), and a profit can be a loss. For -125500 (a loss of 12g 55s) the
-- pieces are -13, 45 and 0, so the window reads "profit 45s", in red. A loss of 150g reads "0c".
-- tests/mw_saleprofit_test.lua puts the window on screen only while the profit is positive; the sale at a loss
-- there is checked as a number (w.profit), never as text.
--
-- Expected: an Arcanite Bar bought for 30g and sold for 17g 45s after the cut is a loss of 12g 55s, and the window
-- says 12g 55s.
Finding("a_loss_in_your_sales_shows_the_wrong_amount", function(check)
  local MAILS = {}
  local MW = Fresh({ pre = function()
    ITEMS[12360] = { name = "Arcanite Bar", icon = 1, stack = 20, sell = 1 }
    function GetInboxNumItems() return #MAILS end
    function GetInboxInvoiceInfo(i) local m = MAILS[i] return m.kind or "seller", m.name, nil, m.bid, m.bid, 0, m.cut or 0, 0, 0, 0, m.n end
    function GetInboxHeaderInfo(i) local m = MAILS[i] return nil, nil, "Auction House", "x", m.bid - (m.cut or 0), 0, m.daysLeft end
    function GetInboxItem() return nil end
    C_Item.GetItemInfoInstant = function(name) for id, it in pairs(ITEMS) do if it.name == name or id == name then return id end end end
  end })
  local function readMail() FireEvent("MAIL_SHOW") FireEvent("MAIL_INBOX_UPDATE") FireEvent("MAIL_CLOSED") end
  MAILS = { { kind = "buyer", name = "Arcanite Bar", bid = 300000, n = 1, daysLeft = 28.5 } }   -- bought for 30g, a day and a half ago
  readMail()
  MAILS[#MAILS + 1] = { name = "Arcanite Bar", bid = 183700, cut = 9200, n = 1, daysLeft = 30 }   -- sold: 17g 45s after the cut
  SERVER, NOW = SERVER + 60, NOW + 60
  readMail()
  local w = MW.Charts.MyWeek()
  if not (w and w.costed == 1 and w.profit == 174500 - 300000) then error("setup: the week's profit isn't -125500 (got " .. tostring(w and w.profit) .. ")") end
  MW.Charts.ShowMySales()
  local seen = {}
  for _, fs in ipairs(FONTSTRINGS) do if fs:IsVisible() and fs.text and fs.text:lower():find("profit", 1, true) then seen[#seen + 1] = fs.text end end
  local all = table.concat(seen, " | ")
  if #seen == 0 then error("setup: no profit line on screen") end
  check(all:find("12g 55s", 1, true) ~= nil, "a loss of 12g 55s is shown as 12g 55s (got " .. all .. ")")
  check(not all:find("rofit 45s", 1, true), "and not as 45s, which is what floor and % make of -125500")
end)

---------------------------------------------------------------------------------------------------------------------

for _, f in ipairs(findings) do
  local failed = 0
  local function check(cond, msg)
    if not cond then failed = failed + 1 write("FAIL: [" .. f[1] .. "] " .. msg .. "\n") end
  end
  local ok, err = pcall(f[2], check)
  if getmetatable(_G) then setmetatable(_G, nil) end
  if not ok then
    write("FINDING " .. f[1] .. ": BROKEN " .. tostring(err) .. "\n")
  else
    write("FINDING " .. f[1] .. ": " .. (failed > 0 and "RED" or "GREEN") .. "\n")
  end
end
