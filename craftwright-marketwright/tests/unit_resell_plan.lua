-- Resell's plan (Resell.lua R.Plan): what to buy from a search's listings, the price to relist at, what it makes, and
-- the split of what's listed against the buy price and the usual price.
dofile(TEST_ROOT .. "/stubs.lua")
LoadAddon()
local R = Marketwright.Resell
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local function L(price, qty, own) return { price = price, qty = qty, own = own } end

-- the owner's example: usually 50s, 20 at 20s, 30 at 45s, 200 at 50s
local p = R.Plan({ L(5000, 200), L(2000, 20), L(4500, 30) }, 5000, { step = 1, min = 10000 })
check(p and p.n == 20 and p.cost == 40000 and p.top == 2000, "buys the 20 at 20s only (got " .. tostring(p and p.n) .. ")")
check(p and p.relist == 4499 and p.wall == 4500, "relists a copper under the 45s wall (got " .. tostring(p and p.relist) .. ")")
check(p and p.net == 4274 and p.profit == 20 * 4274 - 40000 and p.worth == 20 * 4274, "makes 20 x 42s 74c less 4g, after the 5% cut")
check(p and p.split.under == 20 and p.split.mid == 30 and p.split.over == 200, "split: 20 at or under 20s, 30 between, 200 at 50s and up")
check(p and p.ref == 5000 and #p.ladder == 1 and p.ladder[1].price == 2000 and p.ladder[1].qty == 20, "the ladder is what's bought")

-- two cheap prices: both bought, and the wall is the first dear one
p = R.Plan({ L(2000, 20), L(3000, 10), L(4600, 5), L(5000, 100) }, 5000, { step = 1 })
check(p and p.n == 30 and p.cost == 70000 and p.top == 3000 and p.relist == 4599, "both cheap prices, relisted under 46s")
check(p and p.split.under == 30 and p.split.mid == 5 and p.split.over == 100, "split counts the 46s ones between")

-- a cheap price with another cheap one right behind it: buying through it is what clears the way
p = R.Plan({ L(2000, 20), L(3000, 30), L(5000, 200) }, 5000, { step = 1 })
check(p and p.n == 50 and p.relist == 4999, "buys through 30s to relist under 50s (got " .. tostring(p and p.n) .. ")")

-- the wall too near the usual price's 85%: not worth it
local none, why = R.Plan({ L(2000, 20), L(4000, 100) }, 5000, { step = 1 })
check(none == nil and why == "none", "a wall at 40s of a 50s usual: no plan (got " .. tostring(why) .. ")")
-- just at 85%: allowed
p = R.Plan({ L(2000, 20), L(4251, 100) }, 5000, { step = 1 })
check(p and p.relist == 4250, "a relist at exactly 85% of usual is allowed")

-- nobody under the usual price: relisted at it
p = R.Plan({ L(2000, 20), L(6000, 200) }, 5000, { step = 1 })
check(p and p.relist == 5000 and p.wall == nil and p.profit == 20 * 4750 - 40000 and p.split.over == 200, "no wall: relisted at the usual price")

-- whole silver only: the step rounds the relist down
p = R.Plan({ L(2000, 20), L(4550, 30) }, 5000, { step = 100 })
check(p and p.relist == 4400, "steps of a silver: 45s 50c wall, relisted at 44s (got " .. tostring(p and p.relist) .. ")")

-- your own listings: not bought, not undercut, not counted
p = R.Plan({ L(1000, 50, true), L(2000, 20), L(4500, 30, true), L(4800, 10) }, 5000, { step = 1 })
check(p and p.n == 20 and p.relist == 4799 and p.split.under == 20 and p.split.mid == 10, "own listings left out")

-- a budget: as many as it buys, and the rest of that price ahead of yours
p = R.Plan({ L(2000, 20), L(4500, 30) }, 5000, { step = 1, budget = 30000 })
check(p and p.n == 15 and p.cost == 30000 and p.ahead == 5 and p.relist == 4499, "a 3g budget buys 15, 5 left cheaper (got " .. tostring(p and p.n) .. ")")
none, why = R.Plan({ L(2000, 20), L(4500, 30) }, 5000, { step = 1, budget = 1999 })
check(none == nil and why == "none", "a budget under one: none")

-- under the least it must make: nil, why, and the plan for the tooltip
local small, why2, plan = R.Plan({ L(2000, 20), L(4500, 30) }, 5000, { step = 1, min = 50000 })
check(small == nil and why2 == "small" and plan and plan.profit == 45480, "under 5g: small, with the plan")

-- dearer than 70% of usual: never bought, however near the relist
none, why = R.Plan({ L(3600, 20), L(6000, 100) }, 5000, { step = 1 })
check(none == nil and why == "none", "36s of a 50s usual is not cheap: no plan")
p = R.Plan({ L(3500, 20), L(6000, 100) }, 5000, { step = 1 })
check(p and p.n == 20, "35s, exactly 70%, is")

-- no usual price, nothing listed, junk listings
check(R.Plan({ L(2000, 20) }, nil) == nil and select(2, R.Plan({ L(2000, 20) }, 0)) == "usual", "no usual price: none")
check(R.Plan({}, 5000) == nil and R.Plan(nil, 5000) == nil, "nothing listed: none")
p = R.Plan({ L(0, 5), L(2000, 0), L(2000, 20), { price = 2000 }, L(4500, 30) }, 5000, { step = 1 })
check(p and p.n == 20, "listings with no price or quantity are skipped")

-- a wall just over 70% of the usual price is under its 85%: none
check(R.Plan({ L(2500, 1), L(2600, 1) }, 3600, { step = 1 }) == nil, "a wall at 72% of usual: none")

print(fails == 0 and "unit_resell_plan OK" or ("unit_resell_plan: " .. fails .. " failed"))
