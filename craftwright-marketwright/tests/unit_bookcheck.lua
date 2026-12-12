-- Craftwright checks its own recipe book against the game (Craftwright/Book.lua, B.Check). When a profession window
-- of yours opens, each recipe the game lists is looked up in the book: is it there, does it make the same thing and as
-- many, from the same materials, and does the book have you knowing it as the game does; then what the book has for
-- that profession that the game doesn't list. A little a frame, once a window open. Kept in CraftwrightDB.bookCheck,
-- logged in one line, sent with the errors to whoever makes the add-ons (Marketwright's Errors.lua), and said only
-- when asked: /craft check.
dofile(TEST_ROOT .. "/stubs.lua")
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end

REAL_BOOK = true
PROF = { name = "Tailoring", rank = 40, max = 75, open = false }
function GetProfessionInfo(i) return PROF.name, 136249, PROF.rank, PROF.max, 0, 0, 2948 end
KNOWN = { [2385] = true }
C_SpellBook = { IsSpellKnown = function(spell) return KNOWN[spell] or false end }
function UnitLevel() return 22 end
ITEMS[2580] = { name = "Linen Bolt Thing", icon = 1, stack = 20, sell = 30 }
ITEMS[2996] = { name = "Bolt of Linen Cloth", icon = 2, stack = 20, sell = 40 }
ITEMS[2320] = { name = "Coarse Thread", icon = 3, stack = 20, sell = 3 }
ITEMS[4239] = { name = "Forever Cloak", icon = 4, stack = 1, sell = 500 }
ITEMS[1251] = { name = "Linen Bandage", icon = 5, stack = 20, sell = 5 }

-- the game's side: what the open Tailoring window lists
Enum = Enum or {}
Enum.CraftingReagentType = { Modifying = 0, Basic = 1, Finishing = 2 }
GAME = {
  [2385] = { name = "Linen Bolt Thing", learned = true, item = 2580, min = 1, max = 1, mats = { { 2996, 2 }, { 2320, 1 } } },
  -- the book: makes 3, from 4 bolts
  [1244431] = { name = "Forever Cloak", learned = false, item = 4239, min = 1, max = 5, mats = { { 2996, 3 } } },
  [99999] = { name = "Mystery Robe", learned = true, item = 4239, min = 1, max = 1, mats = { { 2996, 1 } } },
  -- the book has it under First Aid
  [3275] = { name = "Linen Bandage", learned = true, item = 1251, min = 1, max = 1, mats = { { 2589, 1 } } },
}
LIST = { 2385, 1244431, 99999, 3275 }
local TS = C_TradeSkillUI
TS.GetBaseProfessionInfo = function() return { professionID = 2948, skillLevel = 40, maxSkillLevel = 75 } end
TS.GetAllRecipeIDs = function() local out = {} for i, id in ipairs(LIST) do out[i] = id end return out end
TS.GetRecipeInfo = function(id)
  local g = GAME[id]
  return g and { recipeID = id, name = g.name, learned = g.learned } or nil
end
TS.GetRecipeSchematic = function(id)
  local g = GAME[id]
  if not g then return nil end
  local slots = {}
  for _, m in ipairs(g.mats) do slots[#slots + 1] = { reagentType = 1, required = true, quantityRequired = m[2], reagents = { { itemID = m[1] } } } end
  slots[#slots + 1] = { reagentType = 0, required = false, quantityRequired = 1, reagents = { { itemID = 7777 } } }   -- optional: not counted
  return { recipeID = id, outputItemID = g.item, quantityMin = g.min, quantityMax = g.max, reagentSlotSchematics = slots }
end

local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
CraftwrightDB.autoRefresh = false
FireEvent("PLAYER_LOGIN")
Advance(0.1)
local B = CW.Book
local DB = CraftwrightDB
local MW = Marketwright
local CHAT = {}
MW.ChatFrame = function() return { AddMessage = function(_, l) CHAT[#CHAT + 1] = l end } end
local function said(pat) for _, l in ipairs(CHAT) do if l:find(pat, 1, true) then return l end end end
local function has(list, text) for _, l in ipairs(list or {}) do if l == text then return true end end return false end
check(B.Check and CW.BookCheckLines, "the check is there")
B.CHECK_STEP = 1   -- a recipe a frame, so the frames can be counted

-- the window opens: nothing for a moment (its list comes in), then the check, a little a frame
FireEvent("TRADE_SKILL_SHOW")
Advance(B.CHECK_WAIT - 0.5)
check(not DB.bookCheck, "not before the window's list is in")
FireEvent("TRADE_SKILL_LIST_UPDATE")
check(not B.CheckState.run, "a list update straight after opening doesn't start it early")
Advance(1)
local e = DB.bookCheck and DB.bookCheck.Tailoring
check(e, "checked, under the profession")
e = e or { found = {} }
check(e.listed == 4 and e.checked == 4 and e.differ == 3 and e.notListed == 0 and e.unanswered == 0,
  "4 checked, 3 differ (got " .. tostring(e.checked) .. ", " .. tostring(e.differ) .. ")")
check(e.frames == 4, "one recipe a frame, not all at once (got " .. tostring(e.frames) .. ")")
check(e.at == SERVER and e.char == CW.Char(), "when, and who")
check(has(e.found, "Forever Cloak (1244431): makes 1-5, the book says 3; takes 3 Bolt of Linen Cloth; the book says 4 Bolt of Linen Cloth"),
  "what it makes and its materials (got " .. tostring(e.found[1]) .. ")")
check(has(e.found, "Mystery Robe (99999): not in the book"), "one the book hasn't got")
check(has(e.found, "Linen Bandage (3275): the book has it under First Aid"), "one under another profession")
check(not e.standIn, "the real book")
local logged
for _, l in ipairs(CW.LogLines()) do if l:find("book check: Tailoring: 4 checked, 3 differ", 1, true) then logged = l end end
check(logged and logged:find("(4 frames)", 1, true), "a line in the log (got " .. tostring(logged) .. ")")
check(#CHAT == 0, "nothing in chat")

-- to whoever makes the add-ons: with the errors Marketwright catches, one per profession
local function report()
  for _, x in ipairs(MarketwrightDB.errors or {}) do if x.kind == "check" and x.key == "book:Tailoring" then return x end end
end
local rp = report()
check(rp and rp.msg == "Craftwright Tailoring: 4 checked, 3 differ" and rp.rev == 1, "reported (got " .. tostring(rp and rp.msg) .. ")")
check(rp and #rp.stack == 3 and has(rp.stack, "Mystery Robe (99999): not in the book"), "with what it found")
check(rp and rp.ok == "2385", "and the recipes confirmed (got " .. tostring(rp and rp.ok) .. ")")

-- how much of the book is confirmed: each recipe the game agreed with, kept account-wide
check(DB.bookSeen and DB.bookSeen[2385] == SERVER and not DB.bookSeen[3275] and not DB.bookSeen[1244431] and not DB.bookSeen[99999],
  "kept: only the one that matched")
local cov = B.Coverage()
check(cov.total == 6 and cov.done == 1 and cov.mine == 1 and cov.theirs == 0, "1 of the book's 6 (got " .. cov.done .. " of " .. cov.total .. ")")
local cl = B.CoverageLines()
check(cl[1] == "Checked against the game: 1 of 6 recipes." and cl[2] == "   So far: Tailoring 1 of 2."
  and cl[3] == "   Nobody has opened: Enchanting, First Aid, Poisons." and #cl == 3,
  "the total, by profession, and what nobody has opened (got " .. tostring(cl[1]) .. " / " .. tostring(cl[2]) .. " / " .. tostring(cl[3]) .. ")")
-- on the collector, guildmates' checks count too: each recipe once, and none the book hasn't got
MarketwrightBrain = { v = 1, collector = true }
MW.Record.Reset()
MarketwrightDB.errorsIn = { { by = "Mate One", id = "1-1", kind = "check", rev = 1, ok = "3275,9200,2385,77777" },
                            { by = "Mate Two", id = "2-1", kind = "error", rev = 1, ok = "7421" } }
cov = B.Coverage()
check(cov.done == 3 and cov.mine == 1 and cov.theirs == 2, "guildmates' too, each once (got " .. cov.done .. ", " .. cov.theirs .. ")")
cl = B.CoverageLines()
check(cl[1] == "Checked against the game: 3 of 6 recipes (1 by you, 2 more by guildmates)."
  and cl[2] == "   So far: First Aid 1 of 1, Poisons 1 of 2, Tailoring 1 of 2.", "who, and by profession (got " .. tostring(cl[1]) .. ")")
MarketwrightBrain = nil
MW.Record.Reset()
MarketwrightDB.errorsIn = nil
check(B.Coverage().done == 1, "not the collector: only this account's")

-- once a window open: opened again soon, not checked again
local first = e
FireEvent("TRADE_SKILL_CLOSE")
FireEvent("TRADE_SKILL_SHOW")
Advance(B.CHECK_WAIT + 1)
check(DB.bookCheck.Tailoring == first, "opened again within " .. B.CHECK_AGAIN .. " s: not checked again")

-- later, with the game's side changed: the cloak isn't listed (you don't know it), and the bolt isn't learned
Advance(B.CHECK_AGAIN)
FireEvent("TRADE_SKILL_CLOSE")
LIST = { 2385, 99999, 3275 }
GAME[2385].learned = false
FireEvent("TRADE_SKILL_SHOW")
Advance(B.CHECK_WAIT + 1)
e = DB.bookCheck.Tailoring
check(e ~= first and e.checked == 3 and e.notListed == 1, "checked again later: one in the book the game doesn't list (got "
  .. tostring(e.notListed) .. ")")
check(has(e.found, "Linen Bolt Thing (2385): the book says you know it, the game doesn't"), "known in the book, not in the game")
check(not DB.bookSeen[2385], "found to differ later: no longer counted as confirmed")
rp = report()
check(rp and rp.rev == 2 and rp.msg == "Craftwright Tailoring: 3 checked, 3 differ, 1 more in the book the game doesn't list",
  "the report replaced, not added (got " .. tostring(rp and rp.msg) .. ")")
-- one you know, missing from the game's list
KNOWN[1244431] = true
B.Forget()
check(B.Check(true), "a check asked for, now")
Advance(1)
e = DB.bookCheck.Tailoring
check(has(e.found, "Forever Cloak (1244431): the book says you know it, the game doesn't list it") and e.notListed == 0,
  "one you know that the game doesn't list: a finding")
KNOWN[1244431] = nil
B.Forget()
GAME[2385].learned = true
-- the game says you know one the book says you don't
KNOWN[2385] = nil
local was = TS.GetRecipeInfo
TS.GetRecipeInfo = function(id) local r = was(id) if r and id == 2385 then r.learned = true end return r end
C_SpellBook.IsSpellKnown = function() return false end
B.Forget()
-- the book reads "known" from the game too (GetRecipeInfo), so this one agrees: no finding
B.Check(true)
Advance(1)
check(not has(DB.bookCheck.Tailoring.found, "Linen Bolt Thing (2385): you know it, the book says you don't"), "the book asks the game too: they agree")
B.MyKnown("Tailoring")[2385] = nil   -- the book's own list, stale
local CheckAgain = B.CheckState
CheckAgain.at = {}
local orig = B.Forget
B.Forget = function() end
B.Check(true)
Advance(1)
check(has(DB.bookCheck.Tailoring.found, "Linen Bolt Thing (2385): you know it, the book says you don't"), "the game knows it, the book's list doesn't")
B.Forget = orig
TS.GetRecipeInfo = was
C_SpellBook.IsSpellKnown = function(spell) return KNOWN[spell] or false end
KNOWN[2385] = true
B.Forget()

-- closed part way: nothing kept, and checked again next time
local before = DB.bookCheck.Tailoring
check(B.Check(true), "started")
FireEvent("TRADE_SKILL_CLOSE")
Advance(1)
check(DB.bookCheck.Tailoring == before and not B.CheckState.run and not B.CheckState.at.Tailoring, "closed part way: nothing kept")

-- not yours, off, or none open: no check
TS.IsTradeSkillLinked = function() return true end
local ok, why = B.Check(true)
check(not ok and why == "no window", "someone else's window: not checked")
TS.IsTradeSkillLinked = nil
DB.off = true
ok, why = B.Check(true)
check(not ok and why == "off", "Craftwright off: not checked")
DB.off = nil

-- a big profession: a little a frame
B.CHECK_STEP = 40
LIST = {}
for i = 1, 100 do LIST[i] = 2385 end
B.Check(true)
Advance(1)
check(DB.bookCheck.Tailoring.frames == 3 and DB.bookCheck.Tailoring.checked == 100, "100 recipes, 40 a frame: 3 frames (got "
  .. tostring(DB.bookCheck.Tailoring.frames) .. ")")
LIST = { 2385, 1244431, 99999, 3275 }

-- findings kept: at most B.CHECK_KEEP
LIST = {}
for i = 1, 40 do LIST[i] = 500000 + i GAME[500000 + i] = { name = "New " .. i, learned = false, item = 4239, min = 1, max = 1, mats = {} } end
LIST[41] = 2385   -- you know it: listed, so not a finding
B.Check(true)
Advance(1)
e = DB.bookCheck.Tailoring
check(e.differ == 40 and #e.found == B.CHECK_KEEP, "40 differ, " .. B.CHECK_KEEP .. " kept (got " .. #e.found .. ")")

-- /craft check: the latest, said only when asked
CHAT = {}
SlashCmdList.CRAFTWRIGHT("check")
check(said("Tailoring, just now: 41 checked, 40 differ, 1 more in the book the game doesn't list"), "/craft check: the summary (got " .. tostring(CHAT[1]) .. ")")
check(said("   New 1 (500001): not in the book") and #CHAT == 10 and said("and 35 more: /craft check tailoring"), "five, and how to see the rest (got " .. #CHAT .. ")")
check(CHAT[1] and CHAT[1]:find("Checked against the game: 1 of 6 recipes.", 1, true), "the total first (got " .. tostring(CHAT[1]) .. ")")
CHAT = {}
SlashCmdList.CRAFTWRIGHT("check tail")
check(#CHAT == 1 + B.CHECK_KEEP + 1 and said("   and 15 more"), "one profession: every finding kept (got " .. #CHAT .. ")")
CHAT = {}
SlashCmdList.CRAFTWRIGHT("check mining")
check(said("no check of mining yet. Checked: Tailoring."), "one not checked yet")
DB.bookCheck = nil
CHAT = {}
SlashCmdList.CRAFTWRIGHT("check")
check(said("no check of your own yet. Open a profession window") and said("Checked against the game: 1 of 6"), "none of your own now: the total still")

-- an error in the check itself: caught, kept for /mw errors, and the check stops
MarketwrightDB.errors = {}
LIST = { 2385 }
local gi = TS.GetRecipeInfo
TS.GetRecipeInfo = function(id) return { recipeID = id, name = {}, learned = true } end
B.Check(true)
Advance(1)
TS.GetRecipeInfo = gi
local caught
for _, x in ipairs(MarketwrightDB.errors) do if x.stack[1] == "caught in the book check" then caught = x end end
check(caught and not B.CheckState.run and not DB.bookCheck, "an error in the check: caught for /mw errors, nothing kept")

-- Craftwright's own guard: an event handler's error goes to /mw errors too
MarketwrightDB.errors = {}
local changed = CW.Changed
CW.Changed = function() error("changed went wrong") end
FireEvent("TRADE_SKILL_CLOSE")
CW.Changed = changed
caught = nil
for _, x in ipairs(MarketwrightDB.errors) do if x.stack[1] == "caught in TRADE_SKILL_CLOSE" and x.msg:find("changed went wrong", 1, true) then caught = x end end
check(caught, "Craftwright's event handler error: kept for /mw errors")

print(fails == 0 and "BOOK CHECK OK" or ("BOOK CHECK FAILS " .. fails))
