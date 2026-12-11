-- Craftwright's orders (Craftwright/Orders.lua): the Waylaid Crates and Craftsman's Writs in your bags, filled the
-- cheapest way, one press a step, and writs' quests accepted and handed in for you. The owner, 10 Dec 2026: "i have an
-- addon that does writ filling - i want to do that at the cheapest possible and auto fill them and stuff. could build
-- into CW".
dofile(TEST_ROOT .. "/stubs.lua")
time = time or os.time
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end

ITEMS[900001] = { name = "Waylaid Crate: Artisan Ingots", icon = 1, stack = 1, sell = 0 }
ITEMS[900002] = { name = "Sealed Engineering Writ", icon = 2, stack = 1, sell = 0 }
ITEMS[12359] = { name = "Thorium Bar", icon = 3, stack = 20, sell = 100 }
ITEMS[6037] = { name = "Truesilver Bar", icon = 4, stack = 20, sell = 100 }
ITEMS[11371] = { name = "Dark Iron Bar", icon = 5, stack = 20, sell = 100 }
ITEMS[11590] = { name = "Mechanical Repair Kit", icon = 6, stack = 20, sell = 100 }
ITEMS[3577] = { name = "Gold Bar", icon = 7, stack = 20, sell = 10 }
ITEMS[264090] = { name = "Craftsman's Writ: Mechanical Repair Kit", icon = 8, stack = 1, sell = 0 }
local CW = LoadAddon()
for _, f in ipairs({ "Flags.lua", "Writs.lua" }) do assert(loadfile(MW_ROOT .. "/" .. f))("Marketwright", {}) end
assert(loadfile(ADDON_ROOT .. "/Writs.lua"))("Craftwright", CW)
assert(loadfile(ADDON_ROOT .. "/Orders.lua"))("Craftwright", CW)
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
CraftwrightDB.autoRefresh = false
FireEvent("PLAYER_LOGIN")
Advance(0.1)
local O = CW.Orders

-- prices: each, from the listings (the ladder is Craftwright's own, not what's tested here)
local EACH = { [12359] = 50, [6037] = 300, [11371] = 20000, [11590] = 500, [3577] = 30 }
CW.BuyCost = function(id, n) local e = EACH[id] if e then return e * n, n, "live" end return nil end
Marketwright.Item = function(id) local e = EACH[id] if e then return e, 50, e end return nil end
-- the kit's recipe: 2 Gold Bars, 60c; you know it only when KNOW says
RECIPES[5001] = { spell = 5001, name = "Mechanical Repair Kit", item = 11590, makes = 1, reagents = { 3577, 2 }, skill = "Engineering", yellow = 1, grey = 2, rank = 1 }
CW.Book.Known.Makers = function(id) if id == 11590 then return { 5001 } end return {} end
-- who knows it: you (KNOW = true), a guildmate (KNOW = "guild"), or nobody
local KNOW = false
CW.Profit.Crafters = function()
  return { { name = "Me", me = true, known = { [5001] = KNOW == true or nil } },
           { name = "Tink", known = { [5001] = KNOW == "guild" or nil } } }
end
local LOG = {}
C_QuestLog = C_QuestLog or {}
C_QuestLog.GetNumQuestLogEntries = function() return #LOG end
C_QuestLog.GetInfo = function(i) return { title = LOG[i] } end

-- a crate of Artisan Ingots, 12 Thorium Bars, and a writ for a Mechanical Repair Kit
AddItem(900001, 1)
AddItem(12359, 12)
AddItem(264090, 1)
local rows, buys = O.Plan()
check(#rows == 2 and rows[1].kind == "crate" and rows[2].kind == "writ", "a crate and a writ (got " .. #rows .. ")")
local crate, writ = rows[1], rows[2]
check(crate.id == 12359 and crate.qty == 20 and crate.short == 8 and crate.cost == 400 and crate.how == "ah",
  "the crate: 20 Thorium Bar, 12 held, 8 to buy for 4s (got " .. tostring(crate.item) .. ", " .. tostring(crate.cost) .. ")")
check(crate.favor == 40, "Artisan Ingots: 40 Favor")
check(writ.id == 11590 and writ.short == 1 and writ.cost == 500 and writ.how == "ah", "the writ: a Repair Kit to buy, 5s")
check(buys[12359] == 8 and buys[11590] == 1, "to buy: 8 Thorium Bar and the kit")
-- crafting it is cheaper, once you know the recipe: not bought
KNOW = true
rows, buys = O.Plan()
check(rows[2].how == "craft" and rows[2].cost == 60 and buys[11590] == nil and buys[3577] == 2,
  "you know the recipe: craft it for 60c, its 2 Gold Bars bought, not the kit")
-- a guildmate knows it, not you: bought
KNOW = "guild"
rows, buys = O.Plan()
check(rows[2].how == "ah" and buys[11590] == 1, "a guildmate's recipe: bought, not crafted")
KNOW = false
-- a bundle you can fill now beats a cheaper one to buy
AddItem(11371, 2)
rows = O.Plan()
check(rows[1].id == 11371 and rows[1].short == 0, "2 Dark Iron Bar held: that bundle, nothing to buy")
RemoveItem(11371, 2)

-- the panel's lines
local title, buy = O.Lines(O.Plan())
check(title == "1 crate, 1 writ" and buy == "Auction house: 2 items, est. 9s", "the panel: what's held and what to get (got '" .. tostring(buy) .. "')")
local tip = O.TipLines((O.Plan()))
check(tip[1][1] == "Artisan Ingots" and tip[1][2] == "20 Thorium Bar, 8 to buy" and tip[2][1] == "Mechanical Repair Kit"
  and tip[2][2] == "Buy it, 5s", "its tooltip, a line a row (got '" .. tip[1][2] .. "', '" .. tip[2][2] .. "')")

-- on Craftwright's own list at the auction house, what you hold counted once: the route's 10 Thorium Bar come first
local b = O.Buys({ [12359] = 10 })
check(#b == 2 and b[1].id == 12359 and b[1].n == 18 and b[1].head == "For your crates" and b[2].id == 11590
  and b[2].head == "For your writs", "the buys: 18 Thorium Bar after the route's 10, then the kit")
CW.S.ctx.ah = true
local L = CW.BuildAHList()
local got = {}
for _, r in ipairs(L.rows) do if r.head == "For your crates" or r.head == "For your writs" then got[#got + 1] = r.n .. " " .. CW.ItemName(r.id) end end
check(table.concat(got, ", ") == "8 Thorium Bar, 1 Mechanical Repair Kit", "on the auction house list (got " .. table.concat(got, ", ") .. ")")
-- with a route that needs 10 of the 12 Thorium Bar you hold: the crate's 20 bought after those
local PLAN, PROF, FN = CW.S.plan, CW.S.prof, CW.ForwardNeeds
CW.S.plan, CW.S.prof = { steps = {} }, { skill = "Engineering" }
CW.ForwardNeeds = function() return { need = { [12359] = 10 }, first = { [12359] = 1 }, usedBy = { [12359] = {} }, recipes = {} } end
L = CW.BuildAHList()
local thor
for _, r in ipairs(L.rows) do if r.head == "For your crates" then thor = r.n end end
check(thor == 18, "the route's 10 first: 18 for the crate (got " .. tostring(thor) .. ")")
CW.S.plan, CW.S.prof, CW.ForwardNeeds = PLAN, PROF, FN
CW.S.ctx.ah = false
-- a name the game hasn't loaded: a bundle's own
local GN = C_Item.GetItemNameByID
C_Item.GetItemNameByID = function(id) if id == 12359 then return nil end return GN(id) end
local GI = C_Item.GetItemInfo
C_Item.GetItemInfo = function(id) if id == 12359 then return nil end return GI(id) end
check(CW.ItemName(12359) == "Thorium Bar" and CW.ItemName(264155) == "Craftsman's Writ: Tuxedo Jacket"
  and CW.ItemName(10036) == "Tuxedo Jacket", "named, not numbered, before the game loads them")
C_Item.GetItemNameByID, C_Item.GetItemInfo = GN, GI

-- the next press: nothing to fill yet, so accept the writ (using it starts its quest)
local nx = O.Next()
check(nx and nx.kind == "accept" and nx.macro:find("^/use %[nocombat%] %d+ %d+$"), "accept the writ (got " .. tostring(nx and nx.kind) .. ")")
-- a sealed writ to open comes before it
AddItem(900002, 1)
nx = O.Next()
check(nx and nx.kind == "open" and nx.label == "Open Sealed Engineering Writ", "open the sealed writ first")
RemoveItem(900002, 1)
-- a craft, its materials in your bags: opens the profession, then crafts
KNOW = true
AddItem(3577, 2)
local OPENED, CRAFTED
local OP, CR = CW.OpenProfession, CW.Craft
CW.OpenProfession = function(skill) OPENED = skill end
CW.Craft = function(sp, n) CRAFTED = sp .. "x" .. n end
nx = O.Next()
check(nx and nx.kind == "craft" and nx.label == "Craft Mechanical Repair Kit" and nx.run and not nx.macro, "craft the kit (got " .. tostring(nx and nx.label) .. ")")
nx.run()
check(OPENED == "Engineering" and not CRAFTED, "Engineering opened first")
-- a material sold by a vendor: bought there, not on the auction house list
local VEND = CW.Vendor
CW.Vendor = function(id) if id == 3577 then return 30 end return VEND(id) end
RemoveItem(3577, 2)
local _, vb = O.Plan()
check(vb[3577] == nil, "Gold Bar from a vendor: not on the auction house list")
CW.Vendor = VEND
AddItem(3577, 1)
nx = O.Next()
check(not (nx and nx.kind == "craft"), "1 Gold Bar of 2 in your bags: no craft yet")
AddItem(3577, 1)
CW.S.ctx.prof, CW.S.openSkill = true, "Engineering"
O.Next().run()
check(CRAFTED == "5001x1", "then crafted (got " .. tostring(CRAFTED) .. ")")
CW.S.ctx.prof, CW.S.openSkill = false, nil
CW.OpenProfession, CW.Craft = OP, CR
RemoveItem(3577, 2)
KNOW = false
-- the 8 bought: fill it, the crate and then the stack of 20
AddItem(12359, 8)
nx = O.Next()
check(nx and nx.kind == "fill" and nx.label == "Fill Artisan Ingots" and nx.macro:find("^/use %[nocombat%] %d+ %d+\n/use %[nocombat%] %d+ %d+$"),
  "fill the crate (got " .. tostring(nx and nx.label) .. ")")
-- each use line refuses in combat: the slots can't be redrawn then
local cb, cs = nx.macro:match("^/use %[nocombat%] (%d+) (%d+)")
local sb, ss = nx.macro:match("\n/use %[nocombat%] (%d+) (%d+)$")
check(BAGS[tonumber(cb)][tonumber(cs)].itemID == 900001 and BAGS[tonumber(sb)][tonumber(ss)].itemID == 12359, "the crate's slot, then the bars'")

-- a stack goes in: what left your bags is kept (for this character), and the crate stays with that bundle till it's full
local function Fill() local f = CraftwrightDB.orderFill return f and f[CW.Char()] end
RemoveItem(12359, 20)
AddItem(12359, 12)
O.Filled("Waylaid Crate: Artisan Ingots", 12359, 20, 20)
check(Fill() and Fill().placed == 8, "8 went in")
AddItem(6037, 10)   -- a full Truesilver bundle, but the crate's on Thorium
rows = O.Plan()
check(rows[1].id == 12359 and rows[1].qty == 12 and rows[1].short == 0 and rows[1].part, "part filled: 12 more Thorium, held")
O.Filled("Waylaid Crate: Artisan Ingots", 12359, 20, 24)
check(Fill() == nil, "full: forgotten")
CraftwrightDB.orderFill = { [CW.Char()] = { crate = "Waylaid Crate: Artisan Ingots", id = 12359, placed = 4 } }
O.Forget()
check(Fill() ~= nil, "the crate still in your bags: kept")
RemoveItem(900001, 1)
O.Forget()
check(Fill() == nil, "the crate gone from your bags: forgotten")

-- writs' quests, for you
local CALLS = {}
local TITLE, CHOICES = "Craftsman's Writ: Mechanical Repair Kit", 0
GetTitleText = function() return TITLE end
AcceptQuest = function() CALLS[#CALLS + 1] = "accept" end
IsQuestCompletable = function() return true end
CompleteQuest = function() CALLS[#CALLS + 1] = "complete" end
GetNumQuestChoices = function() return CHOICES end
GetQuestReward = function(c) CALLS[#CALLS + 1] = "reward " .. tostring(c) end
FireEvent("QUEST_DETAIL")
FireEvent("QUEST_PROGRESS")
FireEvent("QUEST_COMPLETE")
check(table.concat(CALLS, ",") == "accept,complete,reward 0", "accepted, completed, reward taken (got " .. table.concat(CALLS, ",") .. ")")
CALLS = {}
IsQuestCompletable = function() return false end
FireEvent("QUEST_PROGRESS")
check(#CALLS == 0, "the item not with you: not completed")
IsQuestCompletable = function() return true end
CALLS, CHOICES = {}, 2
FireEvent("QUEST_COMPLETE")
check(#CALLS == 0, "a reward to choose: left to you")
CALLS, CHOICES, TITLE = {}, 0, "The Missing Diplomat"
FireEvent("QUEST_DETAIL") FireEvent("QUEST_PROGRESS") FireEvent("QUEST_COMPLETE")
check(#CALLS == 0, "another quest: left alone")
TITLE = "Craftsman's Writ: Mechanical Repair Kit"
CraftwrightDB.ordersAuto = false
FireEvent("QUEST_DETAIL") FireEvent("QUEST_PROGRESS") FireEvent("QUEST_COMPLETE")
check(#CALLS == 0, "auto off: left to you")
CraftwrightDB.ordersAuto = nil
-- at its customer: a writ ready to hand in is picked
local PICKED
C_GossipInfo = { GetActiveQuests = function() return { { title = "Fishing for Trouble", questID = 7, isComplete = true },
  { title = "Craftsman's Writ: Explosive Sheep", questID = 8, isComplete = false },
  { title = TITLE, questID = 9, isComplete = true } } end, SelectActiveQuest = function(q) PICKED = q end }
FireEvent("GOSSIP_SHOW")
check(PICKED == 9, "the writ's quest picked at its customer (got " .. tostring(PICKED) .. ")")
-- handed in: done till the daily reset, and nothing to get for it
C_QuestLog.GetTitleForQuestID = function(q) if q == 9 then return TITLE end end
GetQuestResetTime = function() return 3600 end
FireEvent("QUEST_TURNED_IN", 9)
check(O.DoneUntil(TITLE) == SERVER + 3600, "done for the hour till the reset")
rows, buys = O.Plan()
local w
for _, r in ipairs(rows) do if r.kind == "writ" then w = r end end
check(w and w.done and buys[11590] == nil, "done today: not bought for")
check(O.Next() == nil, "nothing to press for")
SERVER = SERVER + 3601
check(O.DoneUntil(TITLE) == nil, "after the reset: again")
-- accepted already: not again
LOG = { TITLE }
nx = O.Next()
check(nx == nil or nx.kind ~= "accept", "in your quest log: not accepted again")
LOG = {}

-- the panel shows itself with a writ in your bags, with the press's label
O.Update()
local pf = rawget(_G, "CraftwrightOrders")
check(pf and pf:IsShown() and pf.show.next and pf.show.next.kind == "accept", "the panel: shown, the next press set")
check(pf.press:GetAttribute("macrotext") == pf.show.next.macro, "the secure button has the macro")
-- a craft is Craftwright's own press: the secure button stands aside
RemoveItem(12359, 12)
KNOW = true
AddItem(3577, 2)
O.Update()
check(pf.show.next and pf.show.next.kind == "craft" and not pf.press:IsShown(), "a craft: the plain button, no secure one over it")
KNOW = false
RemoveItem(3577, 2)
RemoveItem(264090, 1)
RemoveItem(6037, 10)
O.Update()
check(not pf:IsShown(), "nothing in your bags: hidden")

print(fails == 0 and "ORDERS OK" or ("ORDERS FAILS " .. fails))
