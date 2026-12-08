-- The money list's recipes to learn: their own list (a toggle), only ones a character of yours can learn now and get
-- here, with what learning costs and how soon a day's sales pay it back; a click goes and learns it, then makes it.
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[2840] = { name = "Copper Bar", icon = 1, stack = 20, sell = 2 }
ITEMS[2853] = { name = "Copper Bracers", icon = 5, stack = 1, sell = 20 }
ITEMS[2589] = { name = "Linen Cloth", icon = 8, stack = 20, sell = 1 }
ITEMS[2996] = { name = "Bolt of Linen Cloth", icon = 8, stack = 10, sell = 25 }
ITEMS[2880] = { name = "Weak Flux", icon = 2, stack = 20, sell = 25 }
ITEMS[9999] = { name = "Breastplate", icon = 7, stack = 1, sell = 100 }
ITEMS[4343] = { name = "Brown Linen Pants", icon = 7, stack = 1, sell = 50 }
ITEMS[9261] = { name = "Iron Buckle", icon = 7, stack = 20, sell = 30 }
ITEMS[9251] = { name = "Plans: Iron Buckle", icon = 7, stack = 1, sell = 300 }
ITEMS[9262] = { name = "Heavy Thing", icon = 7, stack = 1, sell = 30 }
ITEMS[9263] = { name = "Junk Ring", icon = 7, stack = 1, sell = 30 }
-- known: bracers (you), bolts (your alt Stickler)
RECIPES[2663] = { spell = 2663, name = "Copper Bracers", skill = "Blacksmithing", item = 2853, makes = 1, reagents = { 2840, 2 }, yellow = 20, grey = 60, rank = 1 }
RECIPES[2963] = { spell = 2963, name = "Bolt of Linen Cloth", skill = "Tailoring", item = 2996, makes = 1, reagents = { 2589, 2 }, yellow = 25, grey = 35, rank = 1 }
-- not known: a trainer's breastplate (55), plans for a buckle from a vendor (50), one above your skill (70), one that
-- loses money (40), a second recipe for the bracers you already make (10); the alt's trainer pants (30)
RECIPES[2667] = { spell = 2667, name = "Breastplate", skill = "Blacksmithing", item = 9999, makes = 1, reagents = { 2840, 12, 2880, 2 }, yellow = 70, grey = 110, rank = 55 }
RECIPES[9201] = { spell = 9201, name = "Iron Buckle", skill = "Blacksmithing", item = 9261, makes = 1, reagents = { 2840, 3 }, yellow = 60, grey = 90, rank = 50 }
RECIPES[9202] = { spell = 9202, name = "Heavy Thing", skill = "Blacksmithing", item = 9262, makes = 1, reagents = { 2840, 3 }, yellow = 80, grey = 100, rank = 70 }
RECIPES[9203] = { spell = 9203, name = "Junk Ring", skill = "Blacksmithing", item = 9263, makes = 1, reagents = { 2840, 4 }, yellow = 50, grey = 80, rank = 40 }
RECIPES[9204] = { spell = 9204, name = "Second Bracers", skill = "Blacksmithing", item = 2853, makes = 1, reagents = { 2840, 1 }, yellow = 20, grey = 40, rank = 10 }
RECIPES[9205] = { spell = 9205, name = "Thorium Thing", skill = "Blacksmithing", item = 9265, makes = 1, reagents = { 2840, 2 }, yellow = 170, grey = 200, rank = 160 }
ITEMS[9265] = { name = "Thorium Thing", icon = 7, stack = 1, sell = 30 }
RECIPES[3914] = { spell = 3914, name = "Brown Linen Pants", skill = "Tailoring", item = 4343, makes = 1, reagents = { 2996, 2 }, yellow = 45, grey = 70, rank = 30 }
VENDOR[2880] = 95
VENDOR[9251] = 1200
LEARN_SRC[9201] = { kind = "item", item = 9251, dynamic = true }
KNOWN[2663] = true

-- this character: Hammer, a blacksmith at 60
function UnitName() return "Hammer" end
PROF.rank, PROF.max = 60, 75
C_SpellBook = { IsSpellKnown = function(spell) return KNOWN[spell] or false end }
local CW = LoadAddon()
CW.DEFAULT_SHARE = 1
local MW = Marketwright
MW.Sync.On = function() return false end
-- your other characters as Hammerprice last read them: Marketwright still reads that record while it's installed
Hammerprice = Hammerprice or { Inventory = {} }
Hammerprice.Inventory.Characters = function()
  return {
    { guid = "Player-1", name = "Hammer-Forever", rec = { level = 15, crafting = { professions = { Blacksmithing = { rank = 60, max = 75 } }, known = { [2663] = true } } } },
    { guid = "Player-2", name = "Stickler", rec = { crafting = { professions = { Tailoring = { rank = 150 } }, known = { [2963] = true } } } },
  }
end
-- their levels and skill caps, as each was when last played
CHARINFO = { Hammer = { level = 15, max = { Blacksmithing = 75 } } }
-- trainers seen: these recipes, at these fees, up to 75
TRAINERS = { [2667] = { rank = 55, cost = 500 }, [9203] = { rank = 40, cost = 100 }, [3914] = { rank = 30, cost = 200 },
                            [9202] = { rank = 70, cost = 900 }, [9205] = { rank = 160, cost = 3000 } }
-- the market
local PRICES = { [2853] = { 5000, 30, 5200 }, [2996] = { 300, 200, 310 }, [2840] = { 90, 500, 100 }, [2589] = { 35, 900, 40 },
                 [9999] = { 30000, 4, 31000 }, [4343] = { 600, 10, 640 }, [9261] = { 4000, 8, 4100 }, [9262] = { 9000, 3, 9100 },
                 [9263] = { 50, 20, 60 }, [9265] = { 20000, 5, 21000 } }
local SOLD = { [2853] = 6, [2996] = 40, [9999] = 1, [4343] = 3, [9261] = 5, [9262] = 4, [9263] = 10, [9265] = 2 }
MW.Item = function(id) local p = PRICES[id] if p then return p[1], p[2], p[3], SERVER - 600 end return nil, 0, nil, SERVER - 600 end
MW.SoldPerDay = function(id) return SOLD[id], 20 end

FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
FireEvent("PLAYER_LOGIN")
Advance(16)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local P = CW.Profit
local function byItem(rows) local t = {} for _, r in ipairs(rows) do t[r.item] = r end return t end

-- the usual list: only what you know
local plain = byItem(P.Find("mine"))
check(plain[2853] and plain[2996], "known crafts listed")
check(not plain[9999] and not plain[9261] and not plain[4343], "nothing you'd have to learn in the usual list")

-- recipes to learn
local rows = P.Find("mine", nil, nil, true)
for _, r in ipairs(rows) do
  print(("  %-20s who %-9s learn %5s (%s)  a day %6s  pays back %s"):format(CW.ItemName(r.item), r.who[1].name, tostring(r.learn.cost),
    r.learn.src.kind .. (r.learn.src.from and ("/" .. r.learn.src.from) or ""), tostring(r.day and math.floor(r.day)), tostring(r.payback)))
end
local L = byItem(rows)
local nowN = 0
for _, r in ipairs(rows) do if not r.blocked then nowN = nowN + 1 end end
check(nowN == 3, "three to learn now: breastplate, buckle, pants (got " .. nowN .. ")")
check(#rows == 5, "and two you can't yet (got " .. #rows .. ")")
check(not L[2853] and not L[2996], "nothing already known")
local heavy = L[9262]
check(heavy and heavy.blocked and heavy.blocked.skill == 70 and not heavy.blocked.rank, "above your skill, under your cap: needs skill 70")
check(heavy and CW.Profit.BlockedText(heavy.blocked) == "Needs skill 70 (you're at 60)", "says so (got " .. tostring(heavy and CW.Profit.BlockedText(heavy.blocked)) .. ")")
local tt = L[9265]
check(tt and tt.blocked and tt.blocked.rank and tt.blocked.rank.name == "Expert", "160, capped at 75: Expert first")
check(tt and CW.Profit.BlockedText(tt.blocked) == "Needs Expert (level 20, you're 15) and skill 160", "and its level (got " .. tostring(tt and CW.Profit.BlockedText(tt.blocked)) .. ")")
check(tt and tt.day and tt.day > 0, "what it would make if you had it")
check(not L[9263], "loses money: left out")
local bp = L[9999]
check(bp and bp.learn.cost == 500 and bp.learn.src.kind == "trainer" and bp.who[1].me, "breastplate: yours, a trainer's 5s")
check(bp and bp.payback and bp.day and math.abs(bp.payback - 500 / bp.day) < 1e-6, "breastplate: days to pay back = fee / a day's profit")
local bk = L[9261]
check(bk and bk.learn.cost == 1200 and bk.learn.src.kind == "item" and bk.learn.src.item == 9251 and bk.learn.src.from == "vendor",
  "buckle: the plans from a vendor, 12s")
local pants = L[4343]
check(pants and pants.who[1].name == "Stickler" and pants.learn.cost == 200, "pants: your alt's to learn, 2s")
check(pants and pants.mats[1].from == "make", "pants: bolts from linen, since Stickler knows bolts")
-- the plans in your bags: free
AddItem(9251, 1)
L = byItem(P.Find("mine", nil, nil, true))
check(L[9261] and L[9261].learn.cost == 0 and L[9261].learn.src.held, "plans held: nothing to pay")
RemoveItem(9251, 1)

-- the panel: a "To learn" toggle, its own list, LEARN where HAVE was
CraftwrightDB.moneyScope = "mine"
CW.UI.ShowMoney()
local btn
for _, f in ipairs(ALLFRAMES) do
  if f:IsVisible() and f.scripts.OnClick then
    for _, fs in ipairs(FONTSTRINGS) do if fs.parent == f and fs.text == "To learn" then btn = f end end
  end
end
check(btn, "a To learn button")
local function visible(item) for _, f in ipairs(ALLFRAMES) do if rawget(f, "row") and f:IsVisible() and f.row.item == item then return f end end end
check(visible(2853) and not visible(9999), "off: the usual list")
btn.scripts.OnClick(btn)
check(CraftwrightDB.moneyLearn, "on")
check(visible(9999) and visible(9261) and visible(4343) and not visible(2853), "on: only recipes to learn")
local seen = {}
for _, fs in ipairs(FONTSTRINGS) do if fs:IsVisible() and fs.text then seen[fs.text] = (seen[fs.text] or 0) + 1 end end
check(seen["LEARN"], "the column says LEARN")
local cnt for t in pairs(seen) do if t:find("to learn now", 1, true) and not t:find("^All") then cnt = t end end
check(cnt and cnt:find("^3 to learn now, 2 not yet %(grey%)"), "the count says what this list is (got " .. tostring(cnt) .. ")")
local rb = visible(9999)
check(rb.spend.text == "5s", "breastplate's fee in the cell (got " .. tostring(rb.spend.text) .. ")")
check(visible(9261).spend.text == "12s", "buckle's plans in the cell")
local cut = false
for _, fs in ipairs(FONTSTRINGS) do if fs:IsVisible() and fs.text and fs.text:find("%.%.%.$") then cut = true print("  cut: " .. fs.text) end end
check(not cut, "nothing cut short")
-- the ones you can't learn yet: listed after, in grey; a click says why
local hv = visible(9262)
check(hv and hv.name.color == CW.UI.T.faint, "can't learn yet: grey")
local order = {}
for _, r in ipairs(CW.UI.MoneyOnScreen()) do order[#order + 1] = r.blocked and "later" or "now" end
check(table.concat(order, " ") == "now now now later later", "the ones you can learn first (got " .. table.concat(order, " ") .. ")")
ERRMSG = nil
hv.scripts.OnClick(hv, "LeftButton")
check(not CW.Job() and tostring(ERRMSG):find("Needs skill 70", 1, true), "a click says why, starts nothing")
hv.scripts.OnEnter(hv)
local htip = table.concat(TIP, " | ")
check(htip:find("If you had it: about", 1, true), "its tooltip: what it would make (got " .. htip .. ")")
-- the total: the three you can learn now
local tsum = { cost = 0, day = 0 }
for _, r in ipairs(rows) do if not r.blocked and r.day then tsum.cost, tsum.day = tsum.cost + r.dayCost, tsum.day + r.day end end
check(seen["All 3 to learn now, a day"], "the total row says what it adds up")
check(seen[CW.Money(tsum.cost)] and seen[CW.Money(tsum.day)], "its spend and profit: " .. CW.Money(tsum.cost) .. ", " .. CW.Money(tsum.day))
-- the tooltip says where and how soon it pays back
rb.scripts.OnEnter(rb)
local tip = table.concat(TIP, " | ")
check(tip:find("Learn it first: at a trainer, 5s", 1, true) and tip:find("pay that back in under a day", 1, true),
  "tooltip: where, what, how soon (got " .. tip .. ")")
-- the alt's row: says who to log on to
local pr = visible(4343)
pr.scripts.OnClick(pr, "LeftButton")
check(not CW.Job(), "the alt's recipe: no job here")
check(tostring(ERRMSG or ""):find("Stickler can learn that", 1, true), "says whose (got " .. tostring(ERRMSG) .. ")")
-- yours: go and learn it, then make it
rb.scripts.OnClick(rb, "LeftButton")
local job = CW.Job()
check(job and job.spell == 2667 and job.learn, "a job to learn and make the breastplate")
Advance(1)
local st = CW.S.plan and CW.S.plan.steps[1]
check(st and st.job and st.learn and st.learn.kind == "trainer" and st.learnCost == 500, "the plan learns it first, at a trainer, 5s")
local learns = st and CW.StepLearns(st) or {}
check(learns[1] and learns[1].spell == 2667, "the route's first stop is learning it")
-- learned: just make it
KNOWN[2667] = true
CraftwrightDB.learned = CraftwrightDB.learned or {}
CraftwrightDB.learned[CW.Char()] = CraftwrightDB.learned[CW.Char()] or {}
CraftwrightDB.learned[CW.Char()][2667] = true
CW.Replan() Advance(1)
st = CW.S.plan and CW.S.plan.steps[1]
check(st and st.job and st.spell == 2667 and not st.learn, "learned: the plan just makes it")
-- a job you already knew how to make stays as it was
CW.StopJob()
CW.StartJob(P.Find("mine")[1], 1)
Advance(1)
st = CW.S.plan and CW.S.plan.steps[1]
check(st and st.job and not st.learn, "a known recipe's job: no learning")
CW.StopJob()
-- off again: the usual list
btn.scripts.OnClick(btn)
check(not CraftwrightDB.moneyLearn and visible(2853) and not visible(4343), "off: back to the usual list")

-- the usual list's total: every row's SPEND and A DAY added up
local all = P.Find("mine")
local cs, ds, n = 0, 0, 0
for _, r in ipairs(all) do if r.day then cs, ds, n = cs + r.dayCost, ds + r.day, n + 1 end end
local seen2 = {}
for _, fs in ipairs(FONTSTRINGS) do if fs:IsVisible() and fs.text then seen2[fs.text] = true end end
check(seen2["All " .. n .. ", a day"], "the total row: All " .. n .. ", a day")
check(seen2[CW.Money(cs)] and seen2[CW.Money(ds)], "spend " .. CW.Money(cs) .. " to make " .. CW.Money(ds))
for _, r in ipairs(all) do
  if r.day and not r.fromHeld then check(math.abs(r.dayCost - r.cost * r.slice) < 1e-6, CW.ItemName(r.item) .. ": spend = cost each x your day's share") end
end
-- big counts fit: 15.4k, 154k
check(CW.UI.ShortCount(9999) == "9999" and CW.UI.ShortCount(15378) == "15.4k" and CW.UI.ShortCount(153782) == "154k"
  and CW.UI.ShortCount(1537820) == "1.5m", "short counts")
-- the auction house's own list shows fewer up than the scan did: the row (its turn and tooltip) follows it, by itself
local rowB = visible(2853)
check(rowB and rowB.row.listed == 30, "bracers: 30 up at the scan (got " .. tostring(rowB and rowB.row.listed) .. ")")
PRICES[2853] = { 5000, 12, 5200 }
C_AuctionHouse = C_AuctionHouse or {}
C_AuctionHouse.GetItemKeyInfo = function() return { isCommodity = true } end
MW.NoteBrowse({ { itemKey = { itemID = 2853, itemLevel = 0, itemSuffix = 0 }, minPrice = 5000, totalQuantity = 12 } })
Advance(1)
rowB = visible(2853)
check(rowB and rowB.row.listed == 12, "up now what the list shows (got " .. tostring(rowB and rowB.row.listed) .. ")")
-- a guildmate picked: what they could learn, from the recipes their copy sent (the owner, 8 Dec 2026: "I want to
-- track to learn for them"). Gizmo: a blacksmith at 60 who knows the bracers; Fuse: at 40, knows nothing
local realGuild = MW.Crafters.Guild
MW.Crafters.Guild = function()
  return { { name = "Gizmo", by = "Gizmo", profs = { Blacksmithing = 60 }, known = { [2663] = true } },
           { name = "Fuse", by = "Fuse", profs = { Blacksmithing = 40 }, known = {} } }
end
local G = byItem(P.Find("guild", nil, "Gizmo", true))
check(G[9999] and G[9999].who[1].name == "Gizmo" and not G[9999].blocked, "Gizmo can learn the breastplate (got " .. tostring(G[9999] and G[9999].who[1].name) .. ")")
check(G[9261] and not G[2853], "the buckle too; not the bracers Gizmo knows")
check(G[9262] and CW.Profit.BlockedText(G[9262].blocked) == "Needs skill 70 (Gizmo's at 60)", "above Gizmo's skill: said by name (got "
  .. tostring(G[9262] and CW.Profit.BlockedText(G[9262].blocked)) .. ")")
-- a guildmate's row, clicked: who to tell, and nothing set going here
local said
local realMsg = CW.Msg
CW.Msg = function(text) said = text end
CW.LearnForMoney(G[9999])
CW.Msg = realMsg
check(said == "Gizmo can learn that: tell them" and not CW.Job(), "clicked: tell Gizmo (got " .. tostring(said) .. ")")
-- the whole guild in scope: a recipe nobody knows lists who could learn it, a guildmate among them
local W = byItem(P.Find("guild", nil, nil, true))
check(not W[9999] and not W[2853], "the guild: nothing anyone knows (the breastplate, learned above; the bracers)")
local bn = {}
for _, c in ipairs(W[9261] and W[9261].who or {}) do bn[c.name] = true end
check(bn.Hammer and bn.Gizmo and not bn.Fuse, "the buckle: you and Gizmo could learn it, Fuse at 40 can't yet")
-- the alt's pants: still yours to learn with the guild in scope
check(W[4343] and W[4343].who[1].name == "Stickler", "your alt's pants still there")
MW.Crafters.Guild = realGuild
print(fails == 0 and "MONEY LEARN OK" or ("MONEY LEARN FAILS " .. fails))
