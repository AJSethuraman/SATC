-- Resell's plan (Resell.lua R.Plan): what to buy from a search's listings, the price to relist at, what it makes, and
-- what's listed in bands of the usual price.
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
local function bands(p) local t = {} for i, b in ipairs(p and p.bands or {}) do t[i] = b.hi .. ":" .. b.qty end return table.concat(t, " ") end
check(bands(p) == "3500:20 4000:0 4500:30 5000:200 5500:0 6000:0", "bands of 50s every 10%: the 45s wall on its own line (got " .. bands(p) .. ")")
check(p and p.ref == 5000 and #p.ladder == 1 and p.ladder[1].price == 2000 and p.ladder[1].qty == 20, "the ladder is what's bought")

-- two cheap prices: both bought, and the wall is the first dear one
p = R.Plan({ L(2000, 20), L(3000, 10), L(4600, 5), L(5000, 100) }, 5000, { step = 1 })
check(p and p.n == 30 and p.cost == 70000 and p.top == 3000 and p.relist == 4599, "both cheap prices, relisted under 46s")
check(bands(p) == "3500:30 4000:0 4500:0 5000:105 5500:0 6000:0", "bands count the 46s ones with the 50s (got " .. bands(p) .. ")")
p = R.Plan({ L(2000, 20), L(4300, 7), L(5500, 9), L(9000, 500) }, 5000, { step = 1 })
check(bands(p) == "3500:20 4000:0 4500:7 5000:0 5500:9 6000:0", "way over usual isn't counted (got " .. bands(p) .. ")")
local bs = bands({ bands = R.Bands({ L(3500, 1), L(3501, 10), L(4000, 2), L(5000, 3), L(6000, 4), L(6001, 5), L(100, 7, true) }, 5000) })
check(bs == "3500:1 4000:12 4500:0 5000:3 5500:0 6000:4", "each band's top price is in it, the next copper in the next; own left out (got " .. bs .. ")")

-- a cheap price with another cheap one right behind it: buying through it is what clears the way
p = R.Plan({ L(2000, 20), L(3000, 30), L(5000, 200) }, 5000, { step = 1 })
check(p and p.n == 50 and p.relist == 4999, "buys through 30s to relist under 50s (got " .. tostring(p and p.n) .. ")")

-- a wall well under the usual price: still relisted under it, when that makes money
p = R.Plan({ L(2000, 20), L(4000, 100), L(4500, 500) }, 5000, { step = 1 })
check(p and p.relist == 3999 and p.profit == 20 * 3799 - 40000, "a wall at 40s of a 50s usual: relisted at 39s 99c (got " .. tostring(p and p.relist) .. ")")

-- the owner's ladder, 10 at each price, usually 50s: buys 20s to 35s, relists under the 41s
p = R.Plan({ L(2000, 10), L(2100, 10), L(2200, 10), L(2300, 10), L(3500, 10), L(4100, 10), L(4200, 10), L(4500, 10), L(5000, 10) }, 5000, { step = 1, min = 10000 })
check(p and p.n == 50 and p.cost == 121000 and p.relist == 4099 and p.wall == 4100, "the owner's ladder: 50 for 12g 10s, relisted at 40s 99c (got " .. tostring(p and p.n) .. ", " .. tostring(p and p.relist) .. ")")
check(p and p.profit == 50 * 3894 - 121000, "the owner's ladder makes +7g 37s (got " .. tostring(p and p.profit) .. ")")
check(bands(p) == "3500:50 4000:0 4500:30 5000:10 5500:0 6000:0", "the owner's ladder in bands (got " .. bands(p) .. ")")
-- one at each price: under the 1g least
local none, why = R.Plan({ L(2000, 1), L(2100, 1), L(2200, 1), L(2300, 1), L(3500, 1), L(4100, 1), L(4200, 1), L(4500, 1), L(5000, 1) }, 5000, { step = 1, min = 10000 })
check(none == nil and why == "small", "one at each price: makes under 1g (got " .. tostring(why) .. ")")

-- nobody else up to 120% of usual: relisted at the usual price, the parked ones not a price
p = R.Plan({ L(2000, 20), L(6500, 200) }, 5000, { step = 1 })
check(p and p.relist == 5000 and p.wall == nil and p.profit == 20 * 4750 - 40000 and bands(p) == "3500:20 4000:0 4500:0 5000:0 5500:0 6000:0", "no wall: relisted at the usual price")
-- the next seller over usual but within 120%: relisted under them, over usual
p = R.Plan({ L(2000, 20), L(6000, 200) }, 5000, { step = 1 })
check(p and p.relist == 5999 and p.wall == 6000, "the next at 60s: relisted at 59s 99c (got " .. tostring(p and p.relist) .. ")")

-- whole silver only: the step rounds the relist down
p = R.Plan({ L(2000, 20), L(4550, 30) }, 5000, { step = 100 })
check(p and p.relist == 4400, "steps of a silver: 45s 50c wall, relisted at 44s (got " .. tostring(p and p.relist) .. ")")

-- your own listings: not bought, not undercut, not counted
p = R.Plan({ L(1000, 50, true), L(2000, 20), L(4500, 30, true), L(4800, 10) }, 5000, { step = 1 })
check(p and p.n == 20 and p.relist == 4799 and bands(p) == "3500:20 4000:0 4500:0 5000:10 5500:0 6000:0", "own listings left out")

-- a budget: as many as it buys, and the rest of that price ahead of yours
p = R.Plan({ L(2000, 20), L(4500, 30) }, 5000, { step = 1, budget = 30000 })
check(p and p.n == 15 and p.cost == 30000 and p.ahead == 5 and p.relist == 4499, "a 3g budget buys 15, 5 left cheaper (got " .. tostring(p and p.n) .. ")")
none, why = R.Plan({ L(2000, 20), L(4500, 30) }, 5000, { step = 1, budget = 1999 })
check(none == nil and why == "none", "a budget under one: none")

-- under the least it must make: nil, why, and the plan for the tooltip
local small, why2, plan = R.Plan({ L(2000, 20), L(4500, 30) }, 5000, { step = 1, min = 50000 })
check(small == nil and why2 == "small" and plan and plan.profit == 45480, "under 5g: small, with the plan")

-- no share of usual says what's cheap: 40s of a 50s usual, with the rest at 48s, is bought
p = R.Plan({ L(4000, 20), L(4800, 100) }, 5000, { step = 1 })
check(p and p.n == 20 and p.relist == 4799, "40s under a 48s wall: bought (got " .. tostring(p and p.n) .. ")")
-- each unit makes 10% on what it cost: a seller that wouldn't isn't bought up to relist a step higher, though the
-- whole would make more (+5g 64s 70c against +4g 73s 80c)
p = R.Plan({ L(2000, 20), L(4600, 10), L(5000, 100) }, 5000, { step = 1 })
check(p and p.n == 20 and p.relist == 4599, "the 46s ones make under 10% at 49s 99c: not bought (got " .. tostring(p and p.n) .. ")")
-- the edge: relisted at 24s 99c it nets 23s 74c, 10% over 21s 58c is 23s 73c 80, over 21s 59c 23s 74c 90
p = R.Plan({ L(2158, 10), L(2500, 1000) }, 2500, { step = 1 })
check(p and p.n == 10 and p.relist == 2499, "10% on what it cost: bought (got " .. tostring(p and p.n) .. ")")
none, why = R.Plan({ L(2159, 10), L(2500, 1000) }, 2500, { step = 1 })
check(none == nil and why == "none", "a copper over: under 10%, none")
-- a seller that does make 10%, with nobody behind them to 120%: bought up, relisted at the usual price
p = R.Plan({ L(2000, 20), L(4000, 100) }, 5000, { step = 1 })
check(p and p.n == 120 and p.relist == 5000 and p.profit == 120 * 4750 - 440000, "the 40s ones bought too, relisted at 50s (got " .. tostring(p and p.n) .. ")")

-- no usual price, nothing listed, junk listings
check(R.Plan({ L(2000, 20) }, nil) == nil and select(2, R.Plan({ L(2000, 20) }, 0)) == "usual", "no usual price: none")
check(R.Plan({}, 5000) == nil and R.Plan(nil, 5000) == nil, "nothing listed: none")
p = R.Plan({ L(0, 5), L(2000, 0), L(2000, 20), { price = 2000 }, L(4500, 30) }, 5000, { step = 1 })
check(p and p.n == 20, "listings with no price or quantity are skipped")

-- a wall just over what was paid: the cut leaves a loss, so both are bought and relisted at the usual price
p = R.Plan({ L(2500, 1), L(2600, 1) }, 3600, { step = 1 })
check(p and p.n == 2 and p.relist == 3600, "a wall 4% over the buy: bought through, relisted at usual (got " .. tostring(p and p.n) .. ")")

print(fails == 0 and "unit_resell_plan OK" or ("unit_resell_plan: " .. fails .. " failed"))
