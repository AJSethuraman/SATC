-- Craftwright's orders (Craftwright/Orders.lua), the review of 11 Dec 2026: a Fill press counted once however many
-- times the game reports it; a bundle the auction house can't cover doesn't win as the cheapest; what's short with no
-- price still goes on the list; done-today and a part-filled crate are each character's own; another quest handed in
-- doesn't mark a writ done; the press does nothing in combat and is redrawn after it; nothing is accepted or handed in
-- with Craftwright off; and a hidden panel doesn't plan.
dofile(TEST_ROOT .. "/stubs.lua")
time = time or os.time
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end

local CRATE = "Waylaid Crate: Artisan Ingots"
local WRIT = "Craftsman's Writ: Mechanical Repair Kit"
ITEMS[900001] = { name = CRATE, icon = 1, stack = 1, sell = 0 }
ITEMS[12359] = { name = "Thorium Bar", icon = 3, stack = 20, sell = 100 }
ITEMS[6037] = { name = "Truesilver Bar", icon = 4, stack = 20, sell = 100 }
ITEMS[11371] = { name = "Dark Iron Bar", icon = 5, stack = 20, sell = 100 }
ITEMS[11590] = { name = "Mechanical Repair Kit", icon = 6, stack = 20, sell = 100 }
ITEMS[264090] = { name = WRIT, icon = 8, stack = 1, sell = 0 }
-- a writ whose wording isn't its item's name (Marketwright/Writs.lua): the game's item is the Micro-Adjustor
ITEMS[264089] = { name = "Craftsman's Writ: Gyromatic Micro-Adjuster", icon = 9, stack = 1, sell = 0 }
ITEMS[10498] = { name = "Gyromatic Micro-Adjustor", icon = 10, stack = 20, sell = 100 }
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

-- this character: two of them on one account (CraftwrightDB is the whole account's)
local NAME = "Alpha Tester"
Marketwright.FullName = function() return NAME end
local function Fill() local f = CraftwrightDB.orderFill return f and f[CW.Char()] end

-- prices: each, and how many are listed (nil: as many as asked for), as Craftwright's BuyCost answers
local EACH = { [12359] = 50, [6037] = 300, [11371] = 20000, [11590] = 500, [10498] = 700 }
local LISTED = {}
CW.BuyCost = function(id, n)
  local e = EACH[id]
  if not e then return nil end
  local l = LISTED[id]
  if l and l < n then return l > 0 and e * l or nil, l, "live" end
  return e * n, n, "live"
end
Marketwright.Item = function(id) local e = EACH[id] if e then return e, 50, e end return nil end
CW.Book.Known.Makers = function() return {} end
local CRAFTERS = {}
CW.Profit.Crafters = function(scope)
  CRAFTERS[#CRAFTERS + 1] = tostring(scope)
  return { { name = "Me", me = true, known = {} } }
end
local LOG = {}
C_QuestLog = C_QuestLog or {}
C_QuestLog.GetNumQuestLogEntries = function() return #LOG end
C_QuestLog.GetInfo = function(i) return { title = LOG[i] } end
local COMBAT = false
InCombatLockdown = function() return COMBAT end

---------------------------------------------------------------------------------------------------------------------
-- a bundle with only a few listed isn't the cheapest
AddItem(900001, 1)
LISTED[12359] = 3
local rows, buys = O.Plan()
check(rows[1].id == 6037 and rows[1].short == 10 and rows[1].cost == 3000 and not rows[1].few,
  "3 Thorium Bar listed of 20: the 10 Truesilver Bar instead (got " .. tostring(rows[1].item) .. ", " .. tostring(rows[1].cost) .. ")")
-- none can be covered: the one with some listed, no cost given for it, and no "est." on the panel
LISTED[6037], LISTED[11371] = 0, 0
rows, buys = O.Plan()
check(rows[1].id == 12359 and rows[1].few and rows[1].cost == nil and buys[12359] == 20,
  "no bundle covered: the Thorium, marked few, no cost (got " .. tostring(rows[1].item) .. ", " .. tostring(rows[1].cost) .. ")")
local _, line = O.Lines(rows, buys)
check(line == "Auction house: 20 Thorium Bar", "few listed: no est. on the panel (got '" .. tostring(line) .. "')")
LISTED = {}

-- no price for anything short: still on the auction house list, and the panel doesn't say nothing to get
local KEEP = EACH
EACH = {}
rows, buys = O.Plan()
check(rows[1].short > 0 and rows[1].cost == nil and buys[rows[1].id] == rows[1].short,
  "no price: what's short still on the list (got " .. tostring(buys[rows[1].id]) .. ")")
_, line = O.Lines(rows, buys)
check(line == "Auction house: " .. rows[1].short .. " " .. rows[1].item, "no price: the panel names it (got '" .. tostring(line) .. "')")
check(#O.Buys() == 1, "no price: on Craftwright's list at the auction house")
EACH = KEEP
-- held in the bank, none in your bags: said so, with nothing to press
BAGS[-1][1] = { itemID = 12359, stackCount = 20 }
rows, buys = O.Plan()
_, line = O.Lines(rows, buys)
check(rows[1].id == 12359 and rows[1].short == 0 and line == "Bank or mail: 20 Thorium Bar",
  "the bars in the bank: said so (got '" .. tostring(line) .. "')")
check(O.Next(rows, O.Bags()) == nil, "none in your bags: nothing to press")
BAGS[-1][1] = nil

---------------------------------------------------------------------------------------------------------------------
-- a Fill press: the game runs PostClick for the press and for the release, and a stack is still counted once
AddItem(12359, 20)
O.Update()
local pf = rawget(_G, "CraftwrightOrders")
local post = pf.press:GetScript("PostClick")
check(pf.show.next and pf.show.next.kind == "fill", "a fill to press")
post(pf.press, "LeftButton", true)
post(pf.press, "LeftButton", false)
RemoveItem(12359, 12)
Advance(2)
check(Fill() and Fill().placed == 12, "12 went in, counted once (got " .. tostring(Fill() and Fill().placed) .. ")")
rows, buys = O.Plan()
check(rows[1].part and rows[1].qty == 8 and rows[1].short == 0 and buys[12359] == nil, "8 more, held: nothing bought")
-- a second press before the first is counted: both stacks, once each
CraftwrightDB.orderFill = nil
AddItem(12359, 12)
O.Update()
post(pf.press, "LeftButton", true)
post(pf.press, "LeftButton", false)
Advance(1)
RemoveItem(12359, 5)
post(pf.press, "LeftButton", true)
post(pf.press, "LeftButton", false)
Advance(1)
RemoveItem(12359, 3)
Advance(2)
check(Fill() and Fill().placed == 8, "two presses, 5 and 3: 8 in (got " .. tostring(Fill() and Fill().placed) .. ")")

---------------------------------------------------------------------------------------------------------------------
-- another character on the account: not its crate, not its hand-in
NAME = "Beta Tester"
rows = O.Plan()
check(not rows[1].part and rows[1].qty == 20, "another character's crate: not part filled (got " .. tostring(rows[1].qty) .. ")")
RemoveItem(900001, 1)
O.Forget()
NAME = "Alpha Tester"
check(Fill() and Fill().placed == 8, "and that character without a crate doesn't forget this one's")
AddItem(900001, 1)
-- what an older copy saved (one for the account) is passed over
CraftwrightDB.orderFill = { crate = CRATE, id = 12359, placed = 4 }
CraftwrightDB.writDone = { [WRIT] = SERVER + 500 }
AddItem(264090, 1)
rows = O.Plan()
check(not rows[1].part and not rows[2].done, "an older copy's saved data: passed over")
O.Filled(CRATE, 12359, 20, CountBags(12359) + 2)
check(Fill() and Fill().placed == 2, "and a fill is kept beside it")
CraftwrightDB.orderFill = nil
RemoveItem(900001, 1)
RemoveItem(12359, CountBags(12359))

-- writs' quests
local CALLS = {}
local TITLE, CHOICES = WRIT, 0
local QTITLE = {}
GetTitleText = function() return TITLE end
AcceptQuest = function() CALLS[#CALLS + 1] = "accept" end
IsQuestCompletable = function() return true end
CompleteQuest = function() CALLS[#CALLS + 1] = "complete" end
GetNumQuestChoices = function() return CHOICES end
GetQuestReward = function(c) CALLS[#CALLS + 1] = "reward " .. tostring(c) end
C_QuestLog.GetTitleForQuestID = function(q) return QTITLE[q] end
GetQuestResetTime = function() return 3600 end

-- a writ's reward window left open, then another quest handed in: the writ isn't done
CHOICES = 2
FireEvent("QUEST_COMPLETE")
QTITLE[77] = "The Missing Diplomat"
FireEvent("QUEST_TURNED_IN", 77)
check(O.DoneUntil(WRIT) == nil, "another quest handed in: the writ not done")
-- the same, the other quest's title not known: its own reward window came between
FireEvent("QUEST_COMPLETE")
TITLE = "The Missing Diplomat"
FireEvent("QUEST_COMPLETE")
FireEvent("QUEST_TURNED_IN", 78)
check(O.DoneUntil(WRIT) == nil, "another quest, title unknown: the writ not done")
-- and by the quest's number, when the game gives the window's
TITLE = WRIT
GetQuestID = function() return 9 end
FireEvent("QUEST_COMPLETE")
FireEvent("QUEST_TURNED_IN", 55)
check(O.DoneUntil(WRIT) == nil, "another quest's number, title unknown: the writ not done")
-- the writ itself, its title not known once handed in: done
FireEvent("QUEST_COMPLETE")
FireEvent("QUEST_TURNED_IN", 9)
check(O.DoneUntil(WRIT) == SERVER + 3600, "the writ handed in, title unknown: done till the reset")
GetQuestID = nil
rows, buys = O.Plan()
check(rows[1].kind == "writ" and rows[1].done and buys[11590] == nil, "done today: not bought for")
-- another character with the same writ hasn't done it
NAME = "Beta Tester"
check(O.DoneUntil(WRIT) == nil, "another character: not done")
rows, buys = O.Plan()
check(not rows[1].done and buys[11590] == 1, "another character: its kit still bought")
NAME = "Alpha Tester"
RemoveItem(264090, 1)

-- a quest worded as the item, its writ worded otherwise: still seen as accepted, and as done
AddItem(264089, 1)
local QT = "Craftsman's Writ: Gyromatic Micro-Adjustor"
LOG = { QT }
rows = O.Plan()
check(rows[1].id == 10498 and rows[1].accepted, "the quest's wording differs from the writ's: accepted all the same")
LOG = {}
QTITLE[31] = QT
FireEvent("QUEST_TURNED_IN", 31)
rows = O.Plan()
check(rows[1].done, "and done when handed in")
RemoveItem(264089, 1)

---------------------------------------------------------------------------------------------------------------------
-- Craftwright off: nothing accepted, completed or handed in for you; a hand-in of yours is still kept
SERVER = SERVER + 3601
AddItem(264090, 1)
CraftwrightDB.off = true
CALLS, CHOICES = {}, 0
local PICKED
C_GossipInfo = { GetActiveQuests = function() return { { title = WRIT, questID = 9, isComplete = true } } end,
  SelectActiveQuest = function(q) PICKED = q end }
FireEvent("QUEST_DETAIL") FireEvent("QUEST_PROGRESS") FireEvent("QUEST_COMPLETE") FireEvent("GOSSIP_SHOW")
check(#CALLS == 0 and PICKED == nil, "off: left to you (got " .. table.concat(CALLS, ",") .. ")")
QTITLE[9] = WRIT
FireEvent("QUEST_TURNED_IN", 9)
check(O.DoneUntil(WRIT) ~= nil, "off: your own hand-in still kept")
local SAID
local MSG = CW.Msg
CW.Msg = function(t) SAID = t end
O.Show()
check(SAID == CW.OFF_SAY, "off: /craft orders says so (got '" .. tostring(SAID) .. "')")
CW.Msg = MSG
-- and no plan on a bag change while off, or with the panel hidden
local PLANS = 0
local PLAN = O.Plan
O.Plan = function(...) PLANS = PLANS + 1 return PLAN(...) end
FireEvent("BAG_UPDATE_DELAYED")
check(PLANS == 0, "off: no plan on a bag change (got " .. PLANS .. ")")
CraftwrightDB.off = nil
CraftwrightDB.ordersHidden = true
FireEvent("BAG_UPDATE_DELAYED")
check(PLANS == 0 and not pf:IsShown(), "hidden: no plan on a bag change (got " .. PLANS .. ")")
-- hidden, a part-filled crate that's gone is still forgotten
CraftwrightDB.orderFill = { [CW.Char()] = { crate = CRATE, id = 12359, placed = 4 } }
FireEvent("BAG_UPDATE_DELAYED")
check(Fill() == nil, "hidden: the crate gone, its part fill forgotten")
CraftwrightDB.ordersHidden = nil
O.Plan = PLAN
-- your own recipes only are asked for, not the guild's
SERVER = SERVER + 3601
CRAFTERS = {}
O.Plan()
check(#CRAFTERS > 0 and table.concat(CRAFTERS, ","):find("guild") == nil, "recipes: yours asked for, not the guild's (got " .. table.concat(CRAFTERS, ",") .. ")")

---------------------------------------------------------------------------------------------------------------------
-- combat: every use line refuses in combat, the label says so, and the press is redrawn when it ends
AddItem(900001, 1)
AddItem(11371, 2)
O.Update()
local nx = pf.show.next
check(nx and nx.kind == "fill", "a fill to press (got " .. tostring(nx and nx.kind) .. ")")
local macro = pf.press:GetAttribute("macrotext")
local lines, guarded = 0, 0
for l in macro:gmatch("[^\n]+") do
  lines = lines + 1
  if l:find("^/use %[nocombat%] %d+ %d+$") then guarded = guarded + 1 end
end
check(lines == 2 and guarded == 2, "the fill: each line refuses in combat (got '" .. macro .. "')")
RemoveItem(900001, 1)
RemoveItem(11371, 2)
O.Update()
check(pf.press:GetAttribute("macrotext"):find("^/use %[nocombat%] %d+ %d+$"), "accepting a writ: refuses in combat")
local before = pf.press:GetAttribute("macrotext")
FireEvent("PLAYER_REGEN_DISABLED")
COMBAT = true
check(pf.show.text:GetText() == "After combat", "in combat: the label says after (got '" .. tostring(pf.show.text:GetText()) .. "')")
RemoveItem(264090, 1)
AddItem(11590, 1)   -- the writ now sits in another slot
AddItem(264090, 1)
FireEvent("BAG_UPDATE_DELAYED")
check(pf.press:GetAttribute("macrotext") == before, "in combat: the press can't change")
COMBAT = false
FireEvent("PLAYER_REGEN_ENABLED")
check(pf.press:GetAttribute("macrotext") ~= before and pf.show.text:GetText() ~= "After combat",
  "combat over: the press redrawn (got '" .. tostring(pf.press:GetAttribute("macrotext")) .. "')")

print(fails == 0 and "FIX CWORDERS OK" or ("FIX CWORDERS FAILS " .. fails))
