-- Sales from lots bought in part: only the units missing count
dofile(TEST_ROOT .. "/stubs.lua")
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
for _, f in ipairs({ "Marketwright.lua", "Kit.lua", "AH.lua", "Inventory.lua", "Sync.lua", "Recipes.lua", "Crafters.lua", "History.lua", "Charts.lua", "Settings.lua" }) do
  assert(loadfile(MW_ROOT .. "/" .. f))("Marketwright", {})
end
local Sold = Marketwright.SoldBetween
local H = 3600
local function L(...) return { ... } end   -- count, buyout, timeLeft, owner, ...
-- 91 of a lot of 6,000 heavy shot bought: 5,909 left at the same 3c each
local s = Sold({ [8068] = L(6000, 18000, 4, "") }, { [8068] = L(5909, 17727, 4, "") }, 0.5 * H, 4, false)
check(s[8068] == 91, "a lot bought in part: 91 (got " .. tostring(s[8068]) .. ")")
-- two lots alike, one bought in part
s = Sold({ [8068] = L(6000, 18000, 4, "", 6000, 18000, 4, "") }, { [8068] = L(6000, 18000, 4, "", 5909, 17727, 4, "") }, 0.5 * H, 4, false)
check(s[8068] == 91, "two lots, one bought in part: 91 (got " .. tostring(s[8068]) .. ")")
-- a whole lot bought
s = Sold({ [8068] = L(6000, 18000, 4, "", 6000, 18000, 4, "") }, { [8068] = L(6000, 18000, 4, "") }, 0.5 * H, 4, false)
check(s[8068] == 6000, "a whole lot gone: 6000 (got " .. tostring(s[8068]) .. ")")
-- a lot with 30 minutes to 2 hours left, gone after 5 hours: could have run out
s = Sold({ [8068] = L(200, 600, 2, "") }, {}, 5 * H, 4, false)
check(s[8068] == nil, "a short one gone: not counted")
-- the short lot still up whole, the long one bought in part
s = Sold({ [8068] = L(200, 600, 2, "", 6000, 18000, 4, "") }, { [8068] = L(200, 600, 2, "", 5000, 15000, 4, "") }, 0.5 * H, 4, false)
check(s[8068] == 1000, "the long lot: 1000 bought (got " .. tostring(s[8068]) .. ")")
-- a new lot at the same price next to the rest of a lot bought from: the 91 still count
s = Sold({ [8068] = L(6000, 18000, 4, "") }, { [8068] = L(5909, 17727, 4, "", 1000, 3000, 4, "") }, 0.5 * H, 4, false)
check(s[8068] == 91, "a new lot at the price: the 91 count (got " .. tostring(s[8068]) .. ")")
-- linen: a stack of 20 bought whole
s = Sold({ [2589] = L(20, 2000, 4, "", 20, 2000, 4, "") }, { [2589] = L(20, 2000, 4, "") }, 3 * H, 4, false)
check(s[2589] == 20, "a stack bought whole: 20")
-- with sellers: Cid took his 6,000 down and put them up again cheaper; Ann's lot lost 500
s = Sold({ [8068] = L(6000, 18000, 4, "Cid", 3000, 9000, 4, "Ann") }, { [8068] = L(6000, 17400, 4, "Cid", 2500, 7500, 4, "Ann") }, 0.5 * H, 4, true)
check(s[8068] == 500, "Cid listed again: not a sale; Ann's 500 are (got " .. tostring(s[8068]) .. ")")
-- listed again without seller names: a lot of 6,000 gone and a fresh lot of 6,000 a little cheaper: not a sale
s = Sold({ [8068] = L(6000, 18000, 4, "") }, { [8068] = L(6000, 17400, 4, "") }, 0.5 * H, 4, false)
check(s[8068] == nil, "a fresh lot of the same size, cheaper: listed again (got " .. tostring(s[8068]) .. ")")
-- ... a fresh lot with less in it (at least half), cheaper: listed again and bought from, the difference bought
-- (errs low: it could be someone else's lot, and all 6,000 bought)
s = Sold({ [8068] = L(6000, 18000, 4, "") }, { [8068] = L(4000, 11600, 4, "") }, 0.5 * H, 4, false)
check(s[8068] == 2000, "listed again cheaper and bought from: 2000 (got " .. tostring(s[8068]) .. ")")
-- ... with less in it, however much: the same reading (if it's someone else's lot, it's short by its 2,000)
s = Sold({ [8068] = L(6000, 18000, 4, "") }, { [8068] = L(2000, 5800, 4, "") }, 0.5 * H, 4, false)
check(s[8068] == 4000, "a smaller fresh lot, cheaper: 4000 (got " .. tostring(s[8068]) .. ")")
-- ... and a same-size lot dearer than the one gone isn't an undercut: the one gone was bought
s = Sold({ [8068] = L(6000, 18000, 4, "") }, { [8068] = L(6000, 24000, 4, "") }, 0.5 * H, 4, false)
check(s[8068] == 6000, "a dearer lot of the same size: the cheap one was bought (got " .. tostring(s[8068]) .. ")")
-- ... nor one that isn't fresh (2 to 12 hours left): it was up before, so it's not a relist of this one
s = Sold({ [8068] = L(6000, 18000, 4, "") }, { [8068] = L(6000, 17400, 3, "") }, 0.5 * H, 4, false)
check(s[8068] == 6000, "a lot that isn't fresh: not a relist (got " .. tostring(s[8068]) .. ")")
-- a long stretch (5 hours): 500 of a lot at 3c with 12+ hours left bought; a lot with 2-12 hours left gone at 2c,
-- cheaper: if it was still up when the 3c ones were bought, it went first (buyers take the cheapest). It was up at a
-- moment in the 5 hours 91% of the time: 500 + 906
s = Sold({ [8068] = L(1000, 3000, 4, "", 1000, 2000, 3, "", 5000, 50000, 4, "") },
         { [8068] = L(500, 1500, 4, "", 5000, 50000, 4, "") }, 5 * H, 4, false)
check(s[8068] == 1406, "gone cheaper than what was bought: likely bought, 500 + 906 (got " .. tostring(s[8068]) .. ")")
-- ... the same at 3c, the price of what was bought: by the share of the sure ones bought (a quarter, with the item's
-- 2 sure lots and the market's), as a steady chance an hour over the time it could have been up: 500 + 526
s = Sold({ [8068] = L(1000, 3000, 4, "", 1000, 3000, 3, "", 5000, 50000, 4, "") },
         { [8068] = L(500, 1500, 4, "", 5000, 50000, 4, "") }, 5 * H, 4, false)
check(s[8068] == 1026, "gone at the price of what was bought: at the sure ones' rate (got " .. tostring(s[8068]) .. ")")
-- the rest of a lot with little time left: bought from, whatever its time left
s = Sold({ [8068] = L(1000, 3000, 2, "") }, { [8068] = L(400, 1200, 2, "") }, 5 * H, 4, false)
check(s[8068] == 600, "a short lot bought in part: 600 (got " .. tostring(s[8068]) .. ")")
-- the same with nothing sure bought: the unsure ones ran out, as far as anyone can tell
s = Sold({ [8068] = L(1000, 3000, 4, "", 1000, 3000, 3, "") }, { [8068] = L(1000, 3000, 4, "") }, 5 * H, 4, false)
check(s[8068] == nil, "nothing sure bought: the short ones ran out (got " .. tostring(s[8068]) .. ")")
-- ... and dearer unsure ones than anything bought aren't counted
s = Sold({ [8068] = L(1000, 3000, 4, "", 1000, 9000, 3, "") }, { [8068] = L(500, 1500, 4, "") }, 5 * H, 4, false)
check(s[8068] == 500, "unsure ones dearer than what was bought: ran out (got " .. tostring(s[8068]) .. ")")
-- a bid-only listing gone: never a sale
s = Sold({ [9999] = L(1, 0, 4, "") }, {}, 5 * H, 4, false)
check(s[9999] == nil, "bid only: not a sale")
print(fails == 0 and "MW LOTS OK" or ("MW LOTS FAILS " .. fails))
