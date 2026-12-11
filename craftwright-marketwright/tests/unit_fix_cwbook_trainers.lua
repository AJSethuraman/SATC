-- What the trainers you've visited listed (Craftwright/Book.lua, B.Trainers) is put together once and kept, not again
-- for every B.Trainer.Get / Cost / Rank: a route asks one of them for every recipe, and each ask walked every
-- trainer's whole list. It's put together again when a trainer's list is added or replaced, or fees are carried over.
dofile(TEST_ROOT .. "/stubs.lua")
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end

REAL_BOOK = true
PROF = { name = "Tailoring", rank = 40, max = 75, open = false }
function GetProfessionInfo(i) return PROF.name, 136249, PROF.rank, PROF.max, 0, 0, 2948 end
C_SpellBook = { IsSpellKnown = function() return false end }
function UnitLevel() return 22 end
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
CraftwrightDB.autoRefresh = false
FireEvent("PLAYER_LOGIN")
Advance(0.1)
local B = CW.Book
local DB = CraftwrightDB

-- none visited
DB.trainerLists, DB.trainerFees = nil, nil
check(B.Trainer.Get(1244431) == nil and next(B.Trainers()) == nil, "no trainer visited: nothing")

-- a first list, written straight into the saved data
DB.trainerLists = { [3363] = { Tailoring = { at = 1, top = 65, spells = { [1244431] = 65 }, fees = { [1244431] = 900 } } } }
check(B.Trainer.Rank(1244431) == 65 and B.Trainer.Cost(1244431) == 900, "a list appears: read")
local t = B.Trainers()
check(B.Trainers() == t, "asked again with nothing changed: the same table, not put together again")
B.Trainer.Get(1244431) B.Trainer.Cost(2385) B.Level.LearnAt(1244431)
check(B.Trainers() == t, "nor for Get, Cost or LearnAt")

-- a trainer's list replaced, as CW.RecordTrainer does (rec[skill] = a new list, the same trainer)
DB.trainerLists[3363].Tailoring = { at = 2, top = 80, count = 2, spells = { [1244431] = 60, [2385] = 80 }, fees = { [2385] = 120 } }
check(B.Trainer.Rank(1244431) == 60 and B.Trainer.Cost(1244431) == nil and B.Trainer.Cost(2385) == 120, "a list replaced: read again")
check(B.Trainers() ~= t, "a new table")
t = B.Trainers()
-- a second profession at the same trainer, and a second trainer
DB.trainerLists[3363]["First Aid"] = { at = 3, top = 40, spells = { [3275] = 40 }, fees = { [3275] = 10 } }
check(B.Trainer.Rank(3275) == 40, "another profession's list at the same trainer: read")
DB.trainerLists[4000] = { Tailoring = { at = 4, top = 80, spells = { [2385] = 80 }, fees = { [2385] = 100 } } }
check(B.Trainer.Cost(2385) == 100, "a second trainer, cheaper: its fee")
-- a list gone
DB.trainerLists[4000] = nil
check(B.Trainer.Cost(2385) == 120, "a trainer's list removed: read again")
-- one swapped for another, the count the same
DB.trainerLists[3363]["First Aid"] = nil
DB.trainerLists[3363].Enchanting = { at = 5, top = 10, spells = { [7421] = 10 }, fees = {} }
check(B.Trainer.Rank(3275) == nil and B.Trainer.Rank(7421) == 10, "one list swapped for another: read again")

-- a list changed in place: B.Trainer.Changed() says so
t = B.Trainers()
DB.trainerLists[3363].Enchanting.spells[7421] = 25
B.Trainer.Changed()
check(B.Trainer.Rank(7421) == 25 and B.Trainers() ~= t, "changed in place, and said: read again")

-- fees carried over from Hammerprice: read after the carry
DB.trainerFees = {}   -- the fee table is there already: the carry adds to it in place
check(B.Trainer.Cost(3275) == nil, "no fee yet")
t = B.Trainers()
DB.hpCarried = nil
Hammerprice = { db = { trainers = { [3275] = { rank = 1, cost = 50 } }, characters = {} } }
check(B.CarryOver() and B.Trainer.Cost(3275) == 50 and B.Trainer.Rank(3275) == 1, "fees carried over: read")
Hammerprice = nil
-- the fee table swapped whole
DB.trainerFees = { [3275] = { rank = 1, cost = 70 } }
check(B.Trainer.Cost(3275) == 70, "another fee table: read")
-- the saved data swapped whole (a reset)
DB.trainerLists = nil
check(B.Trainer.Rank(7421) == nil and B.Trainer.Cost(3275) == 70, "the lists gone: only the fees left")
-- B.Reset reads everything again
t = B.Trainers()
B.Reset()
check(B.Trainers() ~= t, "B.Reset: put together again")

print(fails == 0 and "FIX CWBOOK TRAINERS OK" or ("FIX CWBOOK TRAINERS FAILS " .. fails))
