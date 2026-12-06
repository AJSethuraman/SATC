dofile(TEST_ROOT .. "/stubs.lua")

-- Data: Blacksmithing 55 -> 75
ITEMS[2840] = { name = "Copper Bar", icon = 1, stack = 20, sell = 2 }
ITEMS[2880] = { name = "Weak Flux", icon = 2, stack = 20, sell = 25 }
ITEMS[2835] = { name = "Rough Stone", icon = 3, stack = 20, sell = 1 }
ITEMS[3470] = { name = "Rough Grinding Stone", icon = 4, stack = 20, sell = 2 }
ITEMS[2853] = { name = "Copper Bracers", icon = 5, stack = 1, sell = 20 }
ITEMS[2862] = { name = "Rough Sharpening Stone", icon = 6, stack = 20, sell = 1 }
ITEMS[9999] = { name = "Runed Copper Breastplate of the Exceptionally Long Name", icon = 7, stack = 1, sell = 100 }
ITEMS[2589] = { name = "Linen Cloth", icon = 8, stack = 20, sell = 1 }
ITEMS[7777] = { name = "Plans: Runed Copper Breastplate of the Exceptionally Long Name", icon = 9, stack = 1, sell = 50 }
RECIPES[2663] = { spell = 2663, name = "Copper Bracers", skill = "Blacksmithing", item = 2853, makes = 1, reagents = { 2840, 2 }, yellow = 20, grey = 60, rank = 1 }
RECIPES[3326] = { spell = 3326, name = "Rough Grinding Stone", skill = "Blacksmithing", item = 3470, makes = 1, reagents = { 2835, 2 }, yellow = 45, grey = 65, rank = 25 }
RECIPES[2667] = { spell = 2667, name = "Runed Copper Breastplate of the Exceptionally Long Name", skill = "Blacksmithing", item = 9999, makes = 1, reagents = { 2840, 12, 2880, 2, 2589, 3, 3470, 2 }, yellow = 70, grey = 110, rank = 55 }
MARKET[2840] = 900; MARKET[2835] = 300; MARKET[2589] = 100; MARKET[3470] = 1200; MARKET[9999] = 15000
VENDOR[2880] = 95
KNOWN[2663] = true; KNOWN[3326] = true

local failures = 0
local function check(cond, msg) if not cond then failures = failures + 1 print("FAIL: " .. msg) end end

local CW = LoadAddon()
CW.DEFAULT_SHARE = 1   -- these check the rest with the whole market's sales; the share has its own test
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoOpen = true     -- opening with the profession window is still there when turned on
CraftwrightDB.autoTravel = false   -- the "Go to" labels are checked first; starting by itself is tested at the end
FireEvent("PLAYER_LOGIN")
Advance(0.1)

local function visible(fs) return fs:IsVisible() and fs.text and fs.text ~= "" end
local function overflow(tag)
  for _, fs in ipairs(FONTSTRINGS) do
    if visible(fs) and fs.boxW then
      local w = fs:GetUnboundedStringWidth()
      if w > fs.boxW + 0.5 then failures = failures + 1 print(("OVERFLOW [%s] %q width %.0f > box %d"):format(tag, fs.text, w, fs.boxW)) end
    end
  end
end
local btn = _G.CraftwrightActionButton
local function show(tag)
  Advance(0.05)
  local a = btn.action or {}
  local hint
  for _, fs in ipairs(FONTSTRINGS) do if fs.parent == _G.CraftwrightFrame and fs.boxW == 336 - 70 then hint = fs.text end end
  print(("[%s] %-7s | %s | %s | hint: %s"):format(tag, a.kind or "-", btn.label.text or "", btn.sub.text or "", hint or ""))
  overflow(tag)
  return a
end

-- 1. first run: the window opens itself and says it's ready
check(_G.CraftwrightFrame.shown, "first run shows the window")
local said = false for _, p in ipairs(PRINTS) do if p:find("ready") then said = true end end
check(said, "ready line printed")
SlashCmdList.CRAFTWRIGHT("") Advance(0.1)
check(not _G.CraftwrightFrame.shown, "/cw hides")
PROF.open = true FireEvent("TRADE_SKILL_SHOW") Advance(0.1)
check(_G.CraftwrightFrame.shown, "opens with the profession window")
PROF.open = false FireEvent("TRADE_SKILL_CLOSE")
Advance(0.1)
local a = show("start")
check(_G.CraftwrightFrame.shown, "window shown")
check(a.kind == "info", "start is info (go to AH)")

-- 2. auction house opens: auto refresh searches mats
FireEvent("AUCTION_HOUSE_SHOW")
Advance(1.2)
local searched = {}
for i = 1, 10 do
  Advance(0.25)
  local last = AHCALLS[#AHCALLS]
  if last and last[1] == "search" and not searched[last[2]] then
    searched[last[2]] = true
    local id = last[2]
    local price = ({ [2840] = 610, [2835] = 250, [2589] = 80, [3470] = 1000, [2853] = 30, [9999] = 9000 })[id] or 100
    Hammerprice:Fire("HP_COMMODITY_RESULTS", id, { { price = price, qty = 30 }, { price = price + 50, qty = 200 } })
  end
end
Advance(0.5)
local n = 0 for _ in pairs(searched) do n = n + 1 end
print("searched items:", n)
check(n >= 2, "refresh searched materials")
check(PLAN_VALUES_SEEN[2840] == 610 + 0, "plan used live price for Copper Bar (got " .. tostring(PLAN_VALUES_SEEN[2840]) .. ")")
a = show("at AH")
check(a.kind == "primary" and btn.label.text:find("^Buy"), "at AH: buy")

-- 3. buy: quote then confirm
btn:Click()
a = show("quoting")
check(AHCALLS[#AHCALLS][1] == "start", "StartCommodityPurchase sent")
local q = AHCALLS[#AHCALLS]
FireEvent("COMMODITY_PRICE_UPDATED", 290, 290 * q[3])
a = show("quote in")
check(a.kind == "busy", "the price is what was expected: paid without a second click")
Advance(0.5)
check(AHCALLS[#AHCALLS][1] == "confirm", "confirm sent by itself")
a = show("buying")
FireEvent("COMMODITY_PURCHASE_SUCCEEDED")
a = show("bought, in the mail")
check(not btn.label.text:find("^Buy " .. q[3]), "doesn't offer to buy what's in the mail again")
AddItem(q[2], q[3])
FireEvent("BAG_UPDATE_DELAYED")
a = show("bought")
for _, st in ipairs(CraftwrightDB.lastRoute.steps) do print("   route@bought:", st) end

-- buy until nothing short at AH (max 6 rounds)
for i = 1, 6 do
  if not (btn.action.run and btn.label.text:find("^Buy")) then break end
  btn:Click()
  local c = AHCALLS[#AHCALLS]
  FireEvent("COMMODITY_PRICE_UPDATED", 500, 500 * c[3])
  Advance(0.4)
  btn:Click()
  FireEvent("COMMODITY_PURCHASE_SUCCEEDED")
  AddItem(c[2], c[3])
  show("buy " .. i)
end

-- 4. profession closed -> Open, then Craft
a = show("ready")
check(btn.label.text:find("^Open") or btn.label.text:find("^Craft"), "open or craft next")
-- Craftwright up: the button opens the profession with no window
Advance(0.3)
check(btn.label.text == "Open Blacksmithing" and btn.sub.text:find("No window"), "button opens it, windowless")
btn:Click()
Advance(0.3)
print("   blizzard window shown:", tostring(BLIZZ_SHOWN), "prof open:", tostring(PROF.open), "blizz hears SHOW again:", tostring(BLIZZ:IsEventRegistered("TRADE_SKILL_SHOW")))
check(PROF.open, "profession opened by itself")
check(not BLIZZ_SHOWN, "Blizzard's window never showed")
check(BLIZZ:IsEventRegistered("TRADE_SKILL_SHOW"), "Blizzard's window hears TRADE_SKILL_SHOW again")
Advance(0.7)
CW.traceBuild = true CW.Replan() CW.traceBuild = false
for _, l in ipairs(CW.LogLines()) do if l:find("plan 6[34]:") then print("   " .. l) end end
a = show("prof open")
for _, st in ipairs(CraftwrightDB.lastRoute.steps) do print("   route@open:", st) end
check(btn.label.text:find("^Craft"), "craft after opening")
btn:Click()
local cr = CRAFTED[#CRAFTED]
check(cr ~= nil, "CraftRecipe called")
FireEvent("UNIT_SPELLCAST_START", "player", "g", cr[1])
for i = 1, cr[2] do
  local r = RECIPES[cr[1]]
  for j = 1, #r.reagents, 2 do RemoveItem(r.reagents[j], r.reagents[j + 1]) end
  AddItem(r.item, r.makes)
  FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "g", cr[1])
  if i == 1 then show("crafting") end
end
PROF.rank = PROF.rank + 3
Advance(1)
a = show("after craft")
-- a run that stops by itself (bags, a vendor, anything): it notices, and offers to resume
FireEvent("AUCTION_HOUSE_CLOSED")
AddItem(2835, 200)
CW.Replan() Advance(0.1)
a = show("stall: ready")
if btn.label.text:find("^Open") then btn:Click() Advance(0.7) a = show("stall: opened") end
local runSpell = CRAFTED[#CRAFTED]
btn:Click()
local cr2 = CRAFTED[#CRAFTED]
FireEvent("UNIT_SPELLCAST_START", "player", "g", cr2[1])
FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "g", cr2[1])
Advance(4)
a = show("stalled")
check(btn.label.text:find("^Resume: craft"), "stalled run: resume offered (got " .. btn.label.text .. ")")
-- resume, then the bags fill with a vendor open: notice, sound, and the vendor option
MERCHANT = { { id = 2880, price = 95 } }
FireEvent("MERCHANT_SHOW")
local soundsBefore = SOUNDS
a = show("vendor open")
if btn.label.text:find("^Resume") or btn.label.text:find("^Craft") then
  btn:Click()
  local cr3 = CRAFTED[#CRAFTED]
  FireEvent("UNIT_SPELLCAST_START", "player", "g", cr3[1])
  FillBags(2589)
  FireEvent("UI_ERROR_MESSAGE", 3, "Inventory is full.")
  a = show("bags filled at vendor")
  check(SOUNDS > soundsBefore, "warning sound")
  check(ERRMSG and ERRMSG:find("Bags full"), "message in the middle of the screen (" .. tostring(ERRMSG) .. ")")
  check(not btn.label.text:find("^Crafting"), "not stuck on Crafting")
end
FireEvent("MERCHANT_CLOSED")
for b = 0, 4 do for sl = 1, BAGSIZE do local e = BAGS[b][sl] if e and e.itemID == 2589 and e.stackCount == 1 then BAGS[b][sl] = nil end end end
RemoveItem(2835, 1000)
FireEvent("BAG_UPDATE_DELAYED") Advance(1)
FireEvent("AUCTION_HOUSE_SHOW") Advance(1.5)

-- closing Craftwright closes the windowless profession; opening the profession yourself shows Blizzard's window
SlashCmdList.CRAFTWRIGHT("") Advance(0.1)
check(not PROF.open, "closing Craftwright closed the windowless profession")
C_TradeSkillUI.OpenTradeSkill(197) Advance(0.1)
check(BLIZZ_SHOWN, "your own open shows Blizzard's window")
check(_G.CraftwrightFrame.shown, "and Craftwright with it")
C_TradeSkillUI.CloseTradeSkill() Advance(0.1)
FireEvent("AUCTION_HOUSE_CLOSED") Advance(0.1)
-- 5. bags full -> vendor sells crafts
for b = 0, 4 do for s = 1, BAGSIZE do local e = BAGS[b][s] if e then e.stackCount = ITEMS[e.itemID].stack end end end
FillBags(2589)
FireEvent("BAG_UPDATE_DELAYED")
a = show("bags full")
check(btn.label.text == "Bags are full", "bags full info")
MERCHANT = { { id = 2880, price = 95 } }
FireEvent("MERCHANT_SHOW")
a = show("at vendor")
FireEvent("MERCHANT_CLOSED")
RemoveItem(2589, 5)
for i = 1, 5 do AddItem(2853, 1) end
CraftwrightDB.made["Jesus Macy-Forever"][2853] = 5
FireEvent("MERCHANT_SHOW")
a = show("vendor w/ bracers")
check(btn.label.text:find("^Sell 5"), "sell crafted bracers")
btn:Click() Advance(1) show("sold bracers")
check((SOLD or 0) == 5, "sold 5 (got " .. tostring(SOLD) .. ")")
print("made:", (function() local t = {} for k, v in pairs(CraftwrightDB.made["Jesus Macy-Forever"] or {}) do t[#t + 1] = k .. "=" .. v end return table.concat(t, ",") end)())
if btn.label.text:find("^Sell") then
  btn:Click()
  Advance(1)
  show("sold")
  check((SOLD or 0) > 0, "sold crafts")
end
FireEvent("MERCHANT_CLOSED")

-- 6. compact mode, settings, profession menu, skip
for b = 0, 4 do BAGS[b] = {} end
FireEvent("BAG_UPDATE_DELAYED")
CraftwrightDB.compact = true
show("compact")
CraftwrightDB.compact = false
show("full again")
CW.Skip(RECIPES[2667].spell)
Advance(0.5)
show("skipped breastplate")
CW.Unskip()
Advance(0.5)

-- 7. learn step from a trainer, and a recipe item, with long names
KNOWN[2663] = nil; KNOWN[3326] = nil
CW.Replan() Advance(0.1)
a = show("must learn")
TRAINER = { { name = "Copper Bracers", kind = "available", cost = 100 }, { name = "Rough Grinding Stone", kind = "available", cost = 250 },
            { name = "Runed Copper Breastplate of the Exceptionally Long Name", kind = "available", cost = 5000 } }
FireEvent("TRAINER_SHOW")
a = show("at trainer")
print("   plan learn steps:", (function() local t = {} for _, st in ipairs(CW.S.plan.steps) do if st.learn then t[#t + 1] = RECIPES[st.spell].name end end return table.concat(t, ", ") end)())
print("   tip:", a.tip and #a.tip)
btn:Click()
check(TRAINER[2].kind == "used" and TRAINER[3].kind == "used", "both route recipes learned in one press")
check(TRAINER[1].kind == "available", "left Copper Bracers alone (not in the route)")
FireEvent("TRAINER_UPDATE") Advance(0.6)
a = show("learned")
print("   known now:", CraftwrightDB.learned["Jesus Macy-Forever"][2663], CraftwrightDB.learned["Jesus Macy-Forever"][3326])
FireEvent("TRAINER_CLOSED")
LEARN_SRC[2667] = { kind = "item", item = 7777, price = 25000, from = "auction" }
PRICEDB[7777] = { b = 25000, q = 1, t = SERVER - 1800, v = 25000 }   -- a scan saw one listed half an hour ago
PROF.rank = 60
KNOWN[2663] = true KNOWN[3326] = true
CW.S.books = {}
CraftwrightDB.skip.Blacksmithing = { [2663] = true, [3326] = true }
KNOWN[2667] = nil CraftwrightDB.learned = {}
CW.Replan() Advance(0.1)
a = show("recipe item")
for _, st in ipairs(CraftwrightDB.lastRoute.steps) do print("   recipe route:", st) end
FireEvent("AUCTION_HOUSE_SHOW")
Advance(0.1)
a = show("recipe at AH")
if btn.label.text:find("^Find") then
  btn:Click()
  Hammerprice:Fire("HP_ITEM_RESULTS", { itemID = 7777 }, { { price = 24000, qty = 1, buyout = 24000, auctionID = 55 } })
  a = show("recipe found")
  check(a.kind == "confirm" and a.key == false, "recipe buy needs a click")
  btn:Click()
  Hammerprice:Fire("HP_AH_BOUGHT", 55)
end
FireEvent("AUCTION_HOUSE_CLOSED")
a = show("recipe bought, AH closed")
check(btn.label.text:find("From your mailbox"), "bought recipe: get it from the mailbox")

-- a recipe item the auction house turns out not to have: the route stops counting on it
do
  KNOWN[2667] = nil CraftwrightDB.learned = {} CW.S.books = {} CW.S.transit = nil
  CraftwrightDB.transit = {}
  MAIL[7777] = nil
  LEARN_SRC[2667] = { kind = "item", item = 7777, dynamic = true }
  MARKET[7777] = 25000            -- Hammerprice's average from days ago
  PRICEDB[7777] = nil
  Marketwright.I.Market().searched = {}   -- the plans bought above: no search remembers them
  CraftwrightDB.skip.Blacksmithing = { [2663] = true, [3326] = true }
  CW.Replan() Advance(0.1)
  local before = CraftwrightDB.lastRoute.steps[1] or ""
  check(not before:find("learn:Runed"), "only an average says they exist: the route doesn't count on them (got " .. before .. ")")
  -- a scan two hours ago saw one listed: in the route, at that price
  PRICEDB[7777] = { b = 26000, q = 1, t = SERVER - 7200, v = 25000 }
  CW.Replan() Advance(0.1)
  before = CraftwrightDB.lastRoute.steps[1] or ""
  check(before:find("learn:Runed"), "listed lately: in the route (got " .. before .. ")")
  check(CW.S.plan.steps[1].learnCost == 26000, "priced at the listing, not the average (got " .. tostring(CW.S.plan.steps[1].learnCost) .. ")")
  -- a day and more since: not counted on
  SERVER = SERVER + 86400
  CW.Replan() Advance(0.1)
  check(not (CraftwrightDB.lastRoute.steps[1] or ""):find("learn:Runed"), "seen over a day ago: out")
  SERVER = SERVER - 86400
  CW.Replan() Advance(0.1)
  FireEvent("AUCTION_HOUSE_SHOW") Advance(0.1)
  a = show("plans at AH")
  check(btn.label.text:find("^Find"), "looks for the plans (got " .. btn.label.text .. ")")
  btn:Click()
  Hammerprice:Fire("HP_ITEM_RESULTS", { itemID = 7777 }, {})
  Advance(60)   -- the price refresh that started when the AH opened times out item by item, then re-plans
  a = show("plans: none listed")
  local after = CraftwrightDB.lastRoute.steps[1] or ""
  check(not after:find("learn:Runed"), "none listed: the route drops the plans (got " .. after .. ")")
  check(not btn.label.text:find("^Find"), "stops asking you to find them (got " .. btn.label.text .. ")")
  check(select(2, CW.UnitPrice(7777)) == "gone", "price says none listed")
  FireEvent("AUCTION_HOUSE_CLOSED") Advance(0.1)
  -- an hour later, after a reload: our search still counts (Hammerprice keeps no record of an empty search)
  CW.S.books = {}
  SERVER = SERVER + 3600
  CW.Replan() Advance(0.1)
  after = CraftwrightDB.lastRoute.steps[1] or ""
  check(not after:find("learn:Runed"), "an hour on, still dropped (got " .. after .. ")")
  SERVER = SERVER + 3 * 3600
  CW.Replan() Advance(0.1)
  after = CraftwrightDB.lastRoute.steps[1] or ""
  check(not after:find("learn:Runed"), "4 hours on, still dropped (got " .. after .. ")")
  SERVER = SERVER + 9 * 3600
  CW.Replan() Advance(0.1)
  after = CraftwrightDB.lastRoute.steps[1] or ""
  check(not after:find("learn:Runed"), "12 hours on: the newest look found none, so still out (got " .. after .. ")")
  -- seen listed after our empty search: that wins
  -- our search found none, then Hammerprice saw some listed: they count again
  Hammerprice:Fire("HP_ITEM_RESULTS", { itemID = 7777 }, {})
  CW.S.books = {}
  SERVER = SERVER + 60
  PRICEDB[7777] = { b = 24000, q = 1, t = CW.Now(), s = CW.Now(), v = 25000 }
  CW.Replan() Advance(0.1)
  after = CraftwrightDB.lastRoute.steps[1] or ""
  check(after:find("learn:Runed"), "seen listed after the empty search: back in (got " .. after .. ")")
  -- the same from a Hammerprice full scan an hour ago: not seen, so not listed
  CW.S.books = {}
  PRICEDB[7777] = { b = 24000, q = 0, t = CW.Now() - 86400 * 3, s = CW.Now() - 3600, v = 25000 }
  CW.Replan() Advance(0.1)
  after = CraftwrightDB.lastRoute.steps[1] or ""
  check(not after:find("learn:Runed"), "full scan didn't see it: dropped (got " .. after .. ")")
  -- holding one: free to learn, back in the route
  AddItem(7777, 1)
  CW.Replan() Advance(0.1)
  after = CraftwrightDB.lastRoute.steps[1] or ""
  check(after:find("learn:Runed"), "plans in your bags: in the route (got " .. after .. ")")
  a = show("plans in bags")
  RemoveItem(7777, 1)
  -- a vendor on this continent sells them: in the route, and the button goes there
  PRICEDB[7777] = nil
  LAST_FULL_SCAN = CW.Now() - 600
  QNPCS[8101] = { name = "Kaal Soulreaper", subName = "Blacksmithing Supplies", spawns = { [1638] = { { 50.0, 52.0 } } }, friendlyToFaction = "H" }
  QVENDORS[7777] = { 8101 }
  CW.Replan() Advance(0.1)
  after = CraftwrightDB.lastRoute.steps[1] or ""
  check(after:find("learn:Runed"), "a vendor near you sells them: in the route (got " .. after .. ")")
  a = show("plans from a vendor")
  check(btn.label.text == "Go to Kaal Soulreaper", "goes to the vendor (got " .. btn.label.text .. ")")
  QVENDORS[7777] = nil LAST_FULL_SCAN = nil MARKET[7777] = nil
  LEARN_SRC[2667] = { kind = "item", item = 7777, price = 25000, from = "auction" }
end

KNOWN[2667] = true
CraftwrightDB.skip.Blacksmithing = { [2663] = true, [3326] = true }
CW.Replan() Advance(0.1)
show("long names")
MERCHANT = { { id = 2880, price = 95 } }
FireEvent("MERCHANT_SHOW")
show("vendor flux")
local fluxN = tonumber(btn.label.text:match("^Buy (%d+) Weak Flux$") or 0)
check(fluxN > 0, "vendor sells flux")
btn:Click()
check(CountBags(2880) == fluxN, "bought flux (" .. CountBags(2880) .. " of " .. fluxN .. ")")
show("after flux")
FireEvent("MERCHANT_CLOSED")
for _, fs in ipairs(FONTSTRINGS) do if fs:IsVisible() and fs.text and fs.text ~= "" and fs.boxW then print(("   %3d  %s"):format(fs.boxW, fs.text)) end end
for i, r in ipairs({}) do end
CraftwrightDB.skip.Blacksmithing = nil
-- resale modes: vendor counts the vendor price for crafts; reagent crafts keep their AH price
CraftwrightDB.skip.Blacksmithing = nil
CraftwrightDB.resale = "vendor" CW.Replan() Advance(0.1)
PLAN_OUTPUT_VALUE = CW.buildValues
check(PLAN_OUTPUT_VALUE[9999] == 100, "vendor mode: breastplate worth its vendor price (got " .. tostring(PLAN_OUTPUT_VALUE[9999]) .. ")")
check(PLAN_OUTPUT_VALUE[3470] == ITEMS[3470].sell, "vendor mode: every craft at its vendor price, materials too (got " .. tostring(PLAN_OUTPUT_VALUE[3470]) .. ")")
CraftwrightDB.resale = "ah" CW.Replan() Advance(0.1)
PLAN_OUTPUT_VALUE = CW.buildValues
check(PLAN_OUTPUT_VALUE[9999] == 100, "AH mode, listings only: still the vendor price (got " .. tostring(PLAN_OUTPUT_VALUE[9999]) .. ")")
-- AH mode: lowest listing, commodities only, only as many as are listed
CraftwrightDB.resale = "ah"
-- 10 listed at 5g, under the default minimum of 20: vendor price
Hammerprice:Fire("HP_ITEM_RESULTS", { itemID = 9999 }, { { price = 50000, qty = 10, buyout = 500000 } })
local v, how = CW.Resale(9999, 100)
check(v == 100 and how == "thin", "10 listed, minimum 20: vendor (got " .. tostring(v) .. " " .. tostring(how) .. ")")
-- minimum 5: 10 at 5g less cut, 90 at vendor
CraftwrightDB.minListed = 5
v, how = CW.Resale(9999, 100)
check(math.abs(v - (10 * 47500 + 90 * 100) / 100) < 0.01 and how == "partial", "10 listed, 100 made: 10 at the lowest, 90 at vendor (got " .. tostring(v) .. " " .. tostring(how) .. ")")
Hammerprice:Fire("HP_COMMODITY_RESULTS", 3470, { { price = 1000, qty = 30 } })
v, how = CW.Resale(3470, 20)
check(math.abs(v - 950) < 0.01 and how == "market", "commodity, 20 made, 30 listed: lowest less cut = 950 (got " .. tostring(v) .. ")")
v, how = CW.Resale(3470, 40)
check(math.abs(v - (30 * 950 + 10 * 2) / 40) < 0.01 and how == "partial", "40 made, 30 listed: 30 at 950, 10 at vendor 2 (got " .. tostring(v) .. ")")
Hammerprice:Fire("HP_COMMODITY_RESULTS", 3470, { { price = 2, qty = 500 } })
v, how = CW.Resale(3470, 20)
check(v == 2 and how == "vendorbetter", "AH under vendor: vendor (got " .. tostring(v) .. " " .. tostring(how) .. ")")
CraftwrightDB.minListed = 20
CW.UI.SyncOpts()
CW.Replan() Advance(0.1)
-- keep: nothing back, the route is the materials' cost; no selling offers
CraftwrightDB.resale = "vendor" CW.Replan() Advance(0.1)
local vendorCost = CW.S.plan.cost
CraftwrightDB.resale = "keep" CW.Replan() Advance(0.1)
local allZero = true
for _, v in pairs(CW.buildValues) do if v ~= 0 then allZero = false end end
check(allZero, "keep: no craft is credited anything")
check(CW.S.plan.cost >= vendorCost, "keep route costs at least the vendor route (" .. CW.Money(CW.S.plan.cost) .. " vs " .. CW.Money(vendorCost) .. ")")
CW.UI.SyncOpts()
for _, st in ipairs(CraftwrightDB.lastRoute.steps) do print("   keep route:", st) end
CraftwrightDB.resale = "vendor" CW.Replan() Advance(0.1)
CW.UI.SyncOpts()
-- a price for a route item from anyone's search re-plans; an unrelated item doesn't
local before = CraftwrightDB.lastRoute.at
Advance(3)
local n0 = 0 for _, l in ipairs(CW.LogLines()) do if l:find("re%-planning") then n0 = n0 + 1 end end
Hammerprice:Fire("HP_COMMODITY_RESULTS", 424242, { { price = 5, qty = 1 } }) Advance(3)
local n1 = 0 for _, l in ipairs(CW.LogLines()) do if l:find("re%-planning") then n1 = n1 + 1 end end
check(n1 == n0, "unrelated item: no re-plan")
Hammerprice:Fire("HP_COMMODITY_RESULTS", 2840, { { price = 50, qty = 500 } })
Hammerprice:Fire("HP_COMMODITY_RESULTS", 2835, { { price = 40, qty = 500 } }) Advance(3)
local n2 = 0 for _, l in ipairs(CW.LogLines()) do if l:find("re%-planning") then n2 = n2 + 1 end end
check(n2 == n1 + 1, "route items: one re-plan (got " .. (n2 - n1) .. ")")
check(PLAN_VALUES_SEEN[2840] == 50, "plan used the new Copper Bar price (got " .. tostring(PLAN_VALUES_SEEN[2840]) .. ")")
Hammerprice:Fire("HP_SCAN_DONE") Advance(2)
local n3 = 0 for _, l in ipairs(CW.LogLines()) do if l:find("re%-planning") then n3 = n3 + 1 end end
check(n3 == n2 + 1, "full scan re-plans")
-- going to a vendor: only Weak Flux is missing, and Questie knows who sells it
QVENDORS[2880] = { 3365, 9999999 }
QNPCS[3365] = { name = "Karolek", subName = "Trade Goods", spawns = { [1638] = { { 40.0, 60.0 } } }, friendlyToFaction = "H" }
QNPCS[9999999] = { name = "Alliance Guy", subName = "Trade Goods", spawns = { [1638] = { { 45.0, 50.0 } } }, friendlyToFaction = "A" }
local saveSkip, saveMake, saveRank = CraftwrightDB.skip.Blacksmithing, CraftwrightDB.makeOwn, PROF.rank
KNOWN[2667] = true
CraftwrightDB.skip.Blacksmithing = { [3326] = true, [2663] = true }
CraftwrightDB.makeOwn = false
PROF.rank = 66
RemoveItem(2880, 1000)
AddItem(2840, 400) AddItem(2589, 100) AddItem(3470, 60)
CW.Replan() Advance(0.1)
a = show("flux missing")
check(btn.label.text == "Go to Karolek", "go to the vendor that sells it (got " .. btn.label.text .. ")")
btn:Click()
a = show("on the way")
check(WAYPOINT and WAYPOINT.map == 88 and math.abs(WAYPOINT.x - 0.4) < 1e-6, "map waypoint set")
check(SHOWN_NPC[3365], "Questie marks the vendor")
check(btn.label.text == "Going to Karolek", "button says where you're going")
print("   arrow:", _G.CraftwrightArrow and _G.CraftwrightArrow.shown, _G.CraftwrightArrow and rawget(_G.CraftwrightArrow, "dist") and _G.CraftwrightArrow.dist.text)
check(CVARS.nameplateShowFriends == "1" and CVARS.nameplateShowFriendlyNPCs == "1", "friendly nameplates on while routing")
PLATES.nameplate3 = 3365
FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate3")
check(RAIDMARK.nameplate3 == nil, "no raid marker (blocked on this client)")
check(_G.CraftwrightPlateMarker and _G.CraftwrightPlateMarker.shown, "Craftwright's arrow over their nameplate")
PLATES.nameplate4 = 1234
FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate4")
check(_G.CraftwrightPlateMarker.plate == PLATEFRAMES.nameplate3, "the arrow is on the vendor's nameplate, nobody else's")
PLAYER_X, PLAYER_Y = 401, 601   -- Karolek stands at 400,600
Advance(1)
a = show("next to Karolek")
check(btn.label.text == "Right here: right-click Karolek", "right next to them (got " .. btn.label.text .. ")")
PLAYER_X, PLAYER_Y = 500, 500
MERCHANT = { { id = 2880, price = 95 } }
FireEvent("MERCHANT_SHOW")
a = show("at Karolek")
check(not WAYPOINT and not SHOWN_NPC[3365], "arriving clears the waypoint and the marks")
check(CVARS.nameplateShowFriends == "0" and CVARS.nameplateShowFriendlyNPCs == "0", "nameplate settings back as they were")
check(not _G.CraftwrightPlateMarker.shown, "arrow over the nameplate gone")
check(btn.label.text:find("^Buy %d+ Weak Flux"), "then it buys")
FireEvent("MERCHANT_CLOSED")
RemoveItem(2840, 400) RemoveItem(2589, 100) RemoveItem(3470, 60) RemoveItem(2880, 1000)
CraftwrightDB.skip.Blacksmithing, CraftwrightDB.makeOwn, PROF.rank = saveSkip, saveMake, saveRank
CW.Replan() Advance(0.1)
-- owned materials: bars in the bank steer the route, the bank button takes them out, the mailbox is named
PROF.rank = 55
CW.S.books = {}
MARKET[3470] = 100
CraftwrightDB.skip.Blacksmithing = nil
CW.Replan() Advance(0.1)
local function first() local st = CW.S.plan.steps[1] return st and RECIPES[st.spell].name end
local first0, cost0 = first(), CW.S.plan.cost
for s = 1, 25 do BAGS[-1][s] = { itemID = 2840, stackCount = 20 } end
CW.Replan() Advance(0.1)
local first1 = first()
print("   route first step without / with 500 banked Copper Bar:", first0, "/", first1)
for i, st in ipairs(CraftwrightDB.lastRoute.steps) do print("     ", st) end
check(first0 ~= "Copper Bracers" and first1 == "Copper Bracers", "banked bars steer the route to Copper Bracers")
a = show("bars in bank")
check(btn.label.text:find("From your bank"), "says get them from the bank")
FireEvent("BANKFRAME_OPENED")
a = show("at bank")
check(btn.label.text:find("^Take"), "take at the bank")
btn:Click() Advance(3)
a = show("took")
check(CountBags(2840) >= 100, "bars moved to bags (" .. CountBags(2840) .. ")")
FireEvent("BANKFRAME_CLOSED")
for s = 1, BANKSIZE do BAGS[-1][s] = nil end
RemoveItem(2840, 10000)
CraftwrightDB.skip.Blacksmithing = { [2663] = true, [2667] = true }
MAIL[2835] = 500
RemoveItem(2835, 10000)
CW.Replan() Advance(0.1)
a = show("stone in mail")
check(btn.label.text:find("mailbox"), "names the mailbox")
MAIL[2835] = nil
MARKET[3470] = 1200
CraftwrightDB.skip.Blacksmithing = nil
PROF.rank = 60
CW.Replan() Advance(0.1)
-- making materials: the breastplate makes its own grinding stones, and learns that recipe when it's unknown
CW.S.books = {}
Marketwright.I.Market().searched = {}
PROF.rank = 60
KNOWN[2663] = true KNOWN[3326] = true KNOWN[2667] = true
CraftwrightDB.makeOwn = true
CW.Replan() Advance(0.1)
for _, st in ipairs(CraftwrightDB.lastRoute.steps) do print("   make on:", st) end
local bp
for _, st in ipairs(CW.S.plan.steps) do if st.spell == 2667 then bp = st end end
check(bp and bp.make and bp.make[3470] and bp.make[3470].spell == 3326, "breastplate makes its own grinding stones")
check(bp and (bp.subCrafts or 0) > 0, "counts the grinding stone crafts")
CraftwrightDB.makeOwn = false
CW.Replan() Advance(0.1)
for _, st in ipairs(CraftwrightDB.lastRoute.steps) do print("   make off:", st) end
CraftwrightDB.makeOwn = true
KNOWN[3326] = nil
CraftwrightDB.learned = {}
CW.Replan() Advance(0.1)
for _, st in ipairs(CraftwrightDB.lastRoute.steps) do print("   stone unknown:", st) end
TRAINER = { { name = "Rough Grinding Stone", kind = "available", cost = 100 } }
FireEvent("TRAINER_SHOW")
a = show("trainer: material recipe")
check(btn.label.text == "Learn Rough Grinding Stone", "learns the material's recipe")
btn:Click() FireEvent("TRAINER_UPDATE") Advance(0.6)
FireEvent("TRAINER_CLOSED")
KNOWN[3326] = true
AddItem(2835, 40)
CW.Replan() Advance(0.1)
-- breastplate step with stones to craft: stone in bags covers part
CraftwrightDB.skip.Blacksmithing = { [3326] = false }
a = show("stone in bags")
if btn.label.text:find("^Open") then btn:Click() Advance(0.7) a = show("stone in bags") end
local CWS = CW.S
print("   current step:", RECIPES[CWS.cur.spell].name)
check(CW.UI.nowF.iconBtn:IsShown() and CW.UI.nowF.costBtn:IsShown(), "a step: hovering its icon and cost line still works")
for _, fs in ipairs(FONTSTRINGS) do
  local p = fs.parent
  if fs:IsVisible() and fs.text and fs.text ~= "" and p and p.m then end
end
-- dump visible material rows (row = parent with .m)
local rowsSeen = {}
for _, fs in ipairs(FONTSTRINGS) do
  local p = fs.parent
  if p and rawget(p, "m") and p:IsVisible() and not rowsSeen[p] then rowsSeen[p] = true
    print(("   row: %-22s %8s %8s %12s"):format(p.name.text or "", p.count.text or "", p.each.text or "", p.cost.text or "")) end
end
check(btn.label.text:find("Rough Grinding Stone"), "crafts the grinding stones first")
for _, fs in ipairs(FONTSTRINGS) do if fs:IsVisible() and fs.text and fs.text:find("craft") and fs.boxW and fs.boxW < 120 then print(("   %3d  %s"):format(fs.boxW, fs.text)) end end
-- tooltips: the step's cost line and a material row
local CF = _G.CraftwrightFrame
local function findCostBtn()
  for _, fs in ipairs(FONTSTRINGS) do local p = fs.parent if p and rawget(p, "costBtn") then return p.costBtn end end
end
CW.S.books[2840] = { t = SERVER, total = 230, unit = 610, list = { { price = 600, qty = 30 }, { price = 650, qty = 200 } } }
PROF.rank = 66 CW.Replan() Advance(0.1) show("bp step")
for _, st in ipairs(CraftwrightDB.lastRoute.steps) do print("   route:", st) end
local cb = findCostBtn()
cb.scripts.OnEnter(cb)
print("   -- cost line tooltip --") for _, l in ipairs(TIP) do print("   " .. l) end
for _, fs in ipairs(FONTSTRINGS) do
  local p = fs.parent
  if p and rawget(p, "m") and p:IsVisible() and p.m.id == 2840 then p.scripts.OnEnter(p) break end
end
print("   -- copper bar row tooltip --") for _, l in ipairs(TIP) do print("   " .. l) end
local rowsSeen = {}
for _, fs in ipairs(FONTSTRINGS) do
  local p = fs.parent
  if p and rawget(p, "m") and p:IsVisible() and not rowsSeen[p] then rowsSeen[p] = true
    print(("   row: %-22s %8s %8s %12s"):format(p.name.text or "", p.count.text or "", p.each.text or "", p.cost.text or "")) end
end
RemoveItem(2835, 40)
PROF.rank = 60
-- places: the AH, trainers by rank, the bank, a mailbox, an anvil
QNPCS[8001] = { name = "Auctioneer Stampi", subName = "Auctioneer", spawns = { [1638] = { { 45.0, 55.0 } } }, friendlyToFaction = "H" }
QNPCS[8002] = { name = "Vhan", subName = "Expert Blacksmith", spawns = { [1638] = { { 48.0, 50.0 } } }, friendlyToFaction = "H" }
QNPCS[8003] = { name = "Karn", subName = "Artisan Blacksmith", spawns = { [1638] = { { 60.0, 60.0 } } }, friendlyToFaction = "H" }
QNPCS[8004] = { name = "Banker Bo", subName = "Banker", spawns = { [1638] = { { 47.0, 52.0 } } }, friendlyToFaction = "H" }
QOBJS[9001] = { name = "Mailbox", spawns = { [1638] = { { 49.0, 49.0 } } } }
QOBJS[9002] = { name = "Anvil", spawns = { [1638] = { { 52.0, 52.0 } } } }
QMODS.Townsfolk = QMODS.Townsfolk or {}
QMODS.ProfessionStations = QMODS.ProfessionStations or {}
QMODS.Townsfolk.townsfolk = { Auctioneer = { 8001 }, Banker = { 8004 } }
QMODS.Townsfolk.professionTrainers = { [164] = { 8002, 8003 } }
QMODS.Townsfolk.factionSpecificTownsfolk = { Horde = { Mailbox = { 9001 } } }
QMODS.ProfessionStations.data = { anvil = { 9002 } }
FireEvent("AUCTION_HOUSE_CLOSED") FireEvent("MERCHANT_CLOSED") FireEvent("TRAINER_CLOSED")
Advance(4)
-- AH
for b = 0, 4 do BAGS[b] = {} end
for sl = 1, BANKSIZE do BAGS[-1][sl] = nil end
CraftwrightDB.skip.Blacksmithing = nil KNOWN[2663] = true KNOWN[3326] = true KNOWN[2667] = true
PROF.rank = 55 CW.S.books = {}
CW.Replan() Advance(3.5)
a = show("needs the AH")
check(btn.label.text == "Go to the auction house", "go to the AH (got " .. btn.label.text .. ")")
btn:Click()
check(CW.S.route and CW.S.route.kind == "ah" and WAYPOINT, "route to the auctioneer")
FireEvent("AUCTION_HOUSE_SHOW") Advance(0.1)
check(not CW.S.route, "AH opened: route done")
FireEvent("AUCTION_HOUSE_CLOSED") Advance(3.5)
-- trainer for a recipe: learned at 1 (Apprentice): the nearest trainer
KNOWN[3326] = nil CraftwrightDB.learned = {}
CW.Replan() Advance(3.5)
a = show("needs a trainer")
check(btn.label.text == "Go to Vhan", "nearest trainer who can teach it (got " .. btn.label.text .. ")")
-- at Vhan, who can't teach it: try the next one
TRAINER = {}
PLATES.npc = 8002
FireEvent("TRAINER_SHOW") Advance(3.5)
a = show("Vhan can't")
check(btn.label.text == "Try Karn instead", "next trainer (got " .. btn.label.text .. ")")
FireEvent("TRAINER_CLOSED") CW.S.tried = nil
-- talking to a trainer: "Train me" picked for you
GOSSIP_OPTS = { { name = "Tell me about the loom.", icon = 132053, gossipOptionID = 11 },
                { name = "Train me.", icon = 132058, gossipOptionID = 22 } }
PLATES.npc = 8002
FireEvent("GOSSIP_SHOW")
check(GOSSIP_PICKED == 22, "picked Train me at Vhan (got " .. tostring(GOSSIP_PICKED) .. ")")
GOSSIP_PICKED = nil SHIFT = true FireEvent("GOSSIP_SHOW") SHIFT = false
check(GOSSIP_PICKED == nil, "Shift keeps the chat")
GOSSIP_QUESTS = 1 FireEvent("GOSSIP_SHOW") GOSSIP_QUESTS = 0
check(GOSSIP_PICKED == nil, "a quest offered keeps the chat")
PLATES.npc = 8004 FireEvent("GOSSIP_SHOW")
check(GOSSIP_PICKED == nil, "not at the banker")
GOSSIP_OPTS = { { name = "Train me.", gossipOptionID = 33 } } PLATES.npc = 8003
FireEvent("GOSSIP_SHOW")
check(GOSSIP_PICKED == 33, "picked by its words at Karn (got " .. tostring(GOSSIP_PICKED) .. ")")
GOSSIP_OPTS = { { name = "I wish to unlearn Blacksmithing.", gossipOptionID = 44 } } GOSSIP_PICKED = nil
FireEvent("GOSSIP_SHOW")
check(GOSSIP_PICKED == nil, "never picks unlearn")
GOSSIP_PICKED = nil
-- the list comes a moment after the window: wait for it, don't send you elsewhere
TRAINER = {}
PLATES.npc = 8002
FireEvent("TRAINER_SHOW") Advance(0.6)
a = show("list loading")
check(btn.label.text == "Reading the trainer's list", "waits for the list (got " .. btn.label.text .. ")")
check(not CW.S.route, "no route while the list loads")
TRAINER = { { name = "Rough Grinding Stone", kind = "available", cost = 100 } }
FireEvent("TRAINER_UPDATE") Advance(0.6)
check(TRAINER[1].kind == "used", "learned once the list came in")
FireEvent("TRAINER_UPDATE") Advance(0.6)
FireEvent("TRAINER_CLOSED")
CraftwrightDB.learned = {} CW.S.tried = nil CW.Replan() Advance(3.5)
-- at a trainer who teaches it: learned without a click
TRAINER = { { name = "Rough Grinding Stone", kind = "available", cost = 100 } }
PLATES.npc = 8002
FireEvent("TRAINER_SHOW") Advance(0.6)
check(TRAINER[1].kind == "used", "learned on opening the trainer, no click")
FireEvent("TRAINER_UPDATE") Advance(0.6)
a = show("auto learned")
FireEvent("TRAINER_CLOSED")
KNOWN[3326] = true CW.Replan() Advance(3.5)
GOSSIP_OPTS = { { name = "Train me.", icon = 132058, gossipOptionID = 22 } } GOSSIP_PICKED = nil
local wants = CW.WantsTrainer()
FireEvent("GOSSIP_SHOW")
check((GOSSIP_PICKED ~= nil) == (wants ~= nil), "picks Train me only when the route needs a trainer (wants " .. tostring(wants) .. ")")
GOSSIP_PICKED = nil
-- at the cap: the next rank, trained on opening the trainer
PROF.rank, PROF.max = 75, 75
CraftwrightDB.target.Blacksmithing = 150
CW.Replan() Advance(0.2)
TRAINER = { { name = "Journeyman First Aid", kind = "available", cost = 100 }, { name = "Blacksmithing", kind = "available", cost = 500 },
            { name = "Rough Grinding Stone", kind = "used", cost = 100 } }
FireEvent("TRAINER_SHOW") Advance(0.6)
check(TRAINER[2].kind == "used", "trained Journeyman on opening the trainer")
check(TRAINER[1].kind == "available", "left another profession's rank alone")
a = show("rank trained")
check(btn.label.text:find("^Trained Journeyman"), "shows it trained, doesn't send you elsewhere (got " .. btn.label.text .. ")")
check(not CW.S.route, "no route started")
FireEvent("TRAINER_CLOSED")
PROF.rank, PROF.max = 60, 75 CraftwrightDB.target.Blacksmithing = nil
TRAINER = {}
CW.S.trainedRank = nil CW.S.tried = nil
KNOWN[3326] = true
-- skill cap 75 -> Journeyman; target above the cap
PROF.rank, PROF.max = 75, 75
CraftwrightDB.target.Blacksmithing = 150
CW.Replan() Advance(3.5)
a = show("at the cap")
check(btn.label.text == "Go to Vhan" and btn.sub.text:find("Journeyman"), "Journeyman trainer for the cap at 75")
PROF.max = 150 PROF.rank = 150
CW.Replan() Advance(3.5)
a = show("at 150, target 150")
check(btn.label.text == "Target reached: 150", "at the target and the cap: sends you nowhere (got " .. btn.label.text .. ")")
CraftwrightDB.target.Blacksmithing = 225
CW.Replan() Advance(3.5)
a = show("at 150, target 225")
check(btn.label.text == "Go to Karn", "Expert trainer for the cap at 150 (got " .. btn.label.text .. ")")
PROF.rank, PROF.max = 60, 75 CraftwrightDB.target.Blacksmithing = nil
-- bank and mailbox
for sl = 1, 10 do BAGS[-1][sl] = { itemID = 2835, stackCount = 20 } end
CW.Replan() Advance(3.5)
a = show("stone in the bank")
check(btn.label.text == "Go to the bank", "go to the bank (got " .. btn.label.text .. ")")
for sl = 1, BANKSIZE do BAGS[-1][sl] = nil end
MAIL[2835] = 300
CW.Replan() Advance(3.5)
a = show("stone in the mail")
check(btn.label.text == "Go to a mailbox", "go to a mailbox (got " .. btn.label.text .. ")")
btn:Click()
CraftwrightDB.autoMail = false   -- by hand first; on its own below
FireEvent("MAIL_SHOW") Advance(0.1)
check(not CW.S.route, "mailbox opened: route done")
-- nothing in the inbox yet: says so, doesn't send you anywhere
a = show("mailbox, not here yet")
check(btn.label.text == "Rough Stone isn't here yet", "not here yet (got " .. btn.label.text .. ")")
-- the stone comes: one click takes what the route needs, leaves cash-on-delivery mail alone
INBOX = { { sender = "Auction House", items = { { 2835, 20 }, { 2835, 20 } } },
          { sender = "Bob", cod = 500, items = { { 2835, 20 } } },
          { sender = "Ann", items = { { 2862, 5 } } } }
FireEvent("MAIL_INBOX_UPDATE") Advance(0.1)
a = show("mailbox, stone here")
check(btn.label.text == "Take 40 Rough Stone", "take what the route needs (got " .. btn.label.text .. ")")
local before = CountBags(2835)
btn:Click() Advance(0.1)
a = show("taking mail")
check(btn.label.text == "Taking from your mailbox", "shows it's taking (got " .. btn.label.text .. ")")
Advance(3)
check(CountBags(2835) - before == 40, "took 40 stone (" .. (CountBags(2835) - before) .. ")")
check(#INBOX == 2 and INBOX[1].cod == 500, "left the COD mail")
check(INBOX[2] and INBOX[2].items[1][1] == 2862, "left what the route doesn't use")
a = show("mail taken")
check(not btn.label.text:find("^Take"), "nothing more to take (got " .. btn.label.text .. ")")
-- a second batch arrives: taken one attachment at a time, each once the mailbox shows the last gone
RemoveItem(2835, 40)
INBOX = { { sender = "Auction House", items = { { 2835, 20 } } }, { sender = "Auction House", items = { { 2835, 20 } } } }
MAILTAKES = 0
FireEvent("MAIL_INBOX_UPDATE") Advance(0.1)
a = show("mailbox, two mails")
btn:Click() Advance(3)
check(MAILTAKES == 2 and CountBags(2835) == 40, "took both, once each (" .. MAILTAKES .. " takes)")
check(CW.S.mailTaking == nil, "done when it's done")
FireEvent("MAIL_CLOSED")
-- with Craftwright open, opening the mailbox takes what the route needs, no click
CraftwrightDB.autoMail = true
RemoveItem(2835, 10000)
MAIL[2835] = 60
INBOX = { { sender = "Auction House", items = { { 2835, 20 }, { 2835, 20 }, { 2835, 20 } } }, { sender = "Ann", items = { { 2862, 5 } } } }
CW.Replan() Advance(0.1)
local before2 = CountBags(2835)
FireEvent("MAIL_SHOW") Advance(4)
a = show("mailbox on its own")
check(CountBags(2835) - before2 == 60, "took the stone on opening the mailbox (" .. (CountBags(2835) - before2) .. ")")
check(#INBOX == 1 and INBOX[1].sender == "Ann", "left the rest")
FireEvent("MAIL_CLOSED")
-- closed: nothing taken with the window hidden
CW.UI.Hide()
RemoveItem(2835, 10000) MAIL[2835] = 20
INBOX = { { sender = "Auction House", items = { { 2835, 20 } } } }
FireEvent("MAIL_SHOW") Advance(2)
check(#INBOX == 1, "Craftwright hidden: leaves the mail alone")
FireEvent("MAIL_CLOSED")
CW.UI.Show()
MAIL[2835] = nil INBOX = {}
-- needs an anvil
AddItem(2835, 200)
PROF.open = true FireEvent("TRADE_SKILL_SHOW") Advance(1)
CW.Replan() Advance(3.5)
a = show("craft")
FireEvent("UI_ERROR_MESSAGE", 50, "Requires Anvil")
CW.S.crafting = nil Advance(3.5)
a = show("needs an anvil")
check(btn.label.text == "Go to an anvil", "go to an anvil (got " .. btn.label.text .. ")")
btn:Click()
PLAYER_X, PLAYER_Y = 519, 519   -- walk up to it (anvil at 520,520)
Advance(1)
a = show("at the anvil")
check(not CW.S.route, "at the anvil: route done")
PLAYER_X, PLAYER_Y = 500, 500
RemoveItem(2835, 1000)
-- routes start by themselves; a route stopped by hand isn't restarted
CraftwrightDB.autoTravel = true
for sl = 1, 10 do BAGS[-1][sl] = { itemID = 2835, stackCount = 20 } end
FireEvent("AUCTION_HOUSE_CLOSED") FireEvent("MERCHANT_CLOSED") FireEvent("BANKFRAME_CLOSED")
CW.Replan() Advance(3.5)
a = show("auto: bank")
check(CW.S.route and CW.S.route.kind == "bank", "the bank route started by itself")
check(btn.label.text:find("^Going to"), "button shows the trip")
btn:Click() Advance(3.5)
a = show("auto: stopped")
check(not CW.S.route, "stopped by hand")
check(btn.label.text == "Nothing planned", "stopped by hand: nothing planned (got " .. btn.label.text .. ")")
check(CraftwrightDB.idle and CraftwrightDB.idle[CW.Char()], "kept for the character")
btn:Click() Advance(3.5)
check(not CraftwrightDB.idle[CW.Char()], "a click plans again")
check(btn.label.text == "Go to the bank", "the trip stopped isn't restarted by itself (got " .. btn.label.text .. ")")
FireEvent("BANKFRAME_OPENED") Advance(0.1) FireEvent("BANKFRAME_CLOSED")
for sl = 1, BANKSIZE do BAGS[-1][sl] = nil end
CraftwrightDB.autoTravel = false
CW.S.dismissed = nil
CW.Replan() Advance(3.5)
-- skill bar: a gain slides the fill forward, flashes it, and says what you got; the route ahead starts at your skill
do
  local B = CW.UI.Bar
  PROF.rank = 60 CW.Replan() Advance(3.5)
  local w0 = B.done.w
  check(B.mid.text:find("to go  ·  %d+%%$"), "points to go with percent (got " .. tostring(B.mid.text) .. ")")
  PROF.rank = 61 CW.Replan() Advance(0.1)
  check(B.anim and B.gain == 1, "a gain animates")
  check(B.mid.text:find("^%+1 skill"), "says +1 skill (got " .. tostring(B.mid.text) .. ")")
  check(B:GetScript("OnUpdate") ~= nil, "animating")
  PROF.rank = 62 CW.Replan() Advance(0.1)
  check(B.gain == 2, "gains add up (got " .. tostring(B.gain) .. ")")
  Advance(0.6) CW.UI.BarTick(B)
  check(B.done.w > w0 and math.abs(B.shown - 62) < 0.01, "fill moved to 62 (shown " .. tostring(B.shown) .. ")")
  check(B.glow.alpha and B.glow.alpha > 0, "still flashing")
  Advance(3) CW.UI.BarTick(B)
  check(B.mid.text:find("to go"), "back to points to go (got " .. tostring(B.mid.text) .. ")")
  check(B:GetScript("OnUpdate") == nil, "stops when done")
  print("   bar: " .. B.left.text .. " [" .. B.mid.text .. "] " .. B.right.text .. "  fill " .. string.format("%.1f", B.done.w))
  PROF.rank = 60 CW.Replan() Advance(3.5)
  check(math.abs(B.shown - 60) < 0.01 and not B.anim, "a drop places the fill at once")
end

-- planning another profession: Tailoring, which this character doesn't have
do
  ITEMS[2996] = { name = "Bolt of Linen Cloth", icon = 10, stack = 20, sell = 10 }
  ITEMS[2320] = { name = "Coarse Thread", icon = 11, stack = 20, sell = 2 }
  ITEMS[2569] = { name = "Linen Cloak", icon = 12, stack = 1, sell = 30 }
  ITEMS[2570] = { name = "Simple Linen Pants", icon = 13, stack = 1, sell = 25 }
  RECIPES[2963] = { spell = 2963, name = "Bolt of Linen Cloth", skill = "Tailoring", item = 2996, makes = 1, reagents = { 2589, 2 }, yellow = 25, grey = 55, rank = 1 }
  RECIPES[12044] = { spell = 12044, name = "Simple Linen Pants", skill = "Tailoring", item = 2570, makes = 1, reagents = { 2996, 1, 2320, 1 }, yellow = 30, grey = 60, rank = 1 }
  RECIPES[2387] = { spell = 2387, name = "Linen Cloak", skill = "Tailoring", item = 2569, makes = 1, reagents = { 2996, 1, 2320, 1 }, yellow = 45, grey = 75, rank = 15 }
  VENDOR[2320] = 10
  CraftwrightDB.resale = "vendor"
  CW.UI.ShowPlanner("Tailoring")
  Advance(1)
  local pv = CW.preview
  check(pv and pv.skill == "Tailoring" and not pv.running, "planned Tailoring")
  check(pv and not pv.have, "knows you don't have it")
  local plan = pv and pv.plan
  check(plan and #plan.steps > 0, "a route for a profession you don't have")
  check(plan and plan.stuck and plan.reached == 75, "stops where every recipe is grey (got " .. tostring(plan and plan.reached) .. ")")
  for _, st in ipairs(plan and plan.steps or {}) do
    print(("   plan Tailoring: %d-%d %s x%d %s"):format(st.from, st.to, CW.RecipeName(st.spell), math.ceil(st.crafts - 1e-9), st.cost and CW.Money(st.cost) or "?"))
  end
  local P = _G.CraftwrightPlanner
  check(P and P:IsShown(), "planner window shown")
  overflow("planner")
  for _, fs in ipairs(FONTSTRINGS) do
    if fs:IsVisible() and fs.text and fs.text ~= "" and fs.boxW and rawget(fs, "parent") and (fs.parent == P or (fs.parent and fs.parent.parent == P) or (fs.parent and fs.parent.parent and fs.parent.parent.parent == P)) then
      print(("   planner %3d  %s"):format(fs.boxW, fs.text))
    end
  end
  -- a range inside it
  CW.PlanAny("Tailoring", 1, 50) Advance(1)
  plan = CW.preview.plan
  check(plan and plan.reached == 50 and not plan.stuck, "1 to 50 (got " .. tostring(plan and plan.reached) .. ")")
  -- it follows the settings
  local costVendor = plan.cost
  CraftwrightDB.resale = "keep" CW.Replan() Advance(1)
  check(CW.preview.plan and CW.preview.plan.cost ~= costVendor, "Keep: planned again, costs differ (" .. tostring(costVendor) .. " vs " .. tostring(CW.preview.plan and CW.preview.plan.cost) .. ")")
  CraftwrightDB.resale = "vendor" CW.Replan() Advance(1)
  -- right-click skips in that profession, and plans again
  local first = CW.preview.plan.steps[1].spell
  CW.PreviewSkip(first) Advance(1)
  for _, st in ipairs(CW.preview.plan.steps) do check(st.spell ~= first, "skipped recipe gone from the planned route") end
  check(CraftwrightDB.skip.Tailoring and CraftwrightDB.skip.Tailoring[first], "skip saved for Tailoring")
  CW.PreviewUnskip() Advance(1)
  check(CraftwrightDB.skip.Tailoring == nil, "brought back")
  -- the profession you're on starts at your skill
  CW.UI.ShowPlanner("Blacksmithing") Advance(1)
  check(CW.preview.skill == "Blacksmithing" and CW.preview.from == PROF.rank, "your own profession starts at your skill (" .. tostring(CW.preview.from) .. ")")
  overflow("planner blacksmithing")
  -- /cw plan tail
  SlashCmdList.CRAFTWRIGHT("plan tail") Advance(1)
  check(CW.preview.skill == "Tailoring", "/cw plan tail opens Tailoring")
  P:Hide()
  for id in pairs({ [2963] = 1, [12044] = 1, [2387] = 1 }) do RECIPES[id] = nil end
  CW.preview = nil
end

-- a recipe on a cooldown (a transmute) is never a step
do
  CW.PlanAny("Blacksmithing", 55, 75) Advance(1)
  local used = {}
  for _, st in ipairs(CW.preview.plan.steps) do used[st.spell] = true end
  local cdSpell = next(used)
  Hammerprice.Cooldowns = { c1 = { name = "Transmute", spells = { [cdSpell] = 82800 } } }
  CW.PlanAny("Blacksmithing", 55, 75) Advance(1)
  for _, st in ipairs(CW.preview.plan.steps) do check(st.spell ~= cdSpell, "cooldown recipe left out of the route") end
  Hammerprice.Cooldowns = nil
  CW.preview = nil
end

-- AH mode with sales per day (Marketwright's): only what sells in a day counts at the AH price
do
  local MW = Marketwright
  local realSold = MW.SoldPerDay
  MW.SoldPerDay = function(id) if id == 9999 then return 9.6, 5 elseif id == 2853 then return 0, 5 end return nil, 5 end
  CraftwrightDB.resale = "ah" CraftwrightDB.minListed = 0
  CW.S.books[9999] = { t = CW.Now(), list = { { price = 50000, qty = 30 } }, total = 30, unit = 50000 }
  local each, how, m, onAH = CW.Resale(9999, 20)
  check(how == "partial" and onAH == 10, "10 of 20 at the AH (9.6 a day, rounded), the rest vendored (got " .. tostring(how) .. " " .. tostring(onAH) .. ")")
  CW.S.books[2853] = { t = CW.Now(), list = { { price = 900, qty = 50 } }, total = 50, unit = 900 }
  local _, how2 = CW.Resale(2853, 20)
  check(how2 == "nodemand", "none selling: vendor price (got " .. tostring(how2) .. ")")
  MW.SoldPerDay = realSold
  CraftwrightDB.resale = "vendor" CraftwrightDB.minListed = 20
  CW.S.books = {}
end

-- with Marketwright: its newest scan wins for prices, and its sales per day
do
  local now = CW.Now()
  PRICEDB[2840] = { b = 900, q = 50, t = now - 3600, s = now - 3600, v = 950 }
  local MW = Marketwright
  local saved = { Item = MW.Item, SoldPerDay = MW.SoldPerDay, Status = MW.Status }
  MW.Item = function(id)
    if id == 2840 then return 700, 30, 750, now - 600 end
    if id == 2880 then return nil, 0, nil, now - 600 end
    return nil, 0, nil, now - 600
  end
  MW.SoldPerDay = function(id) if id == 9999 then return 12, 20 end return 0, 20 end
  MW.Status = function() return now - 600, 1000, 200, 20, 2 end
  local u, kind, t = CW.LiveUnit(2840)
  check(u == 700 and kind == "recent" and t == now - 600, "Marketwright's newer scan wins (got " .. tostring(u) .. " " .. tostring(kind) .. ")")
  local m = CW.Market(2840)
  check(m and m.lowest == 700 and m.listed == 30, "market from Marketwright")
  PRICEDB[2840].s, PRICEDB[2840].t = now - 60, now - 60
  check(CW.LiveUnit(2840) == 900, "Hammerprice's newer search wins over an older scan")
  local _, k2 = CW.LiveUnit(3470)
  check(k2 == "gone", "not in Marketwright's latest scan: none listed (got " .. tostring(k2) .. ")")
  local pd, from = CW.Demand(9999)
  check(pd == 12 and from == "scans", "sales per day from Marketwright")
  check(CW.DemandInfo() == 2, "Marketwright's days of scans")
  for k, f in pairs(saved) do MW[k] = f end
  PRICEDB[2840] = nil
end

-- 8. no learner record -> open to read
NO_LEARNER = true CW.Replan() Advance(0.1)
show("unread")
NO_LEARNER = nil

-- 9. settings, menu, log
CW.UI.SyncOpts()
CW.UI.ShowLog()
Advance(0.2)
overflow("settings")

for _, p in ipairs(PRINTS) do if p:find("error") then failures = failures + 1 print("PRINT: " .. p) end end
for _, l in ipairs(CW.LogLines()) do if l:find("error") then failures = failures + 1 print("LOG: " .. l) end end
print(failures == 0 and "ALL OK" or (failures .. " FAILURES"))
