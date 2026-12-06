-- A recipe to learn from the auction house costs its cheapest listing: you buy one. Searched at 50g, 75g and 75g,
-- it said 66.7g, the average a material is priced at (the cheapest 20).
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[6662] = { name = "Recipe: Elixir of Strength", icon = 1, stack = 1, sell = 500 }
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
CraftwrightDB.autoRefresh = false
FireEvent("PLAYER_LOGIN") Advance(0.1)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
FireEvent("AUCTION_HOUSE_SHOW") Advance(1)
Marketwright.AH.Deliver("item", 6662, { { price = 750000, qty = 1 }, { price = 500000, qty = 1 }, { price = 750000, qty = 1 } }, true)
Advance(0.5)
local b = CW.S.books[6662]
check(b and math.floor(b.unit + 0.5) == 666667, "the search is in, its average 66g 66s 67c (got " .. tostring(b and b.unit) .. ")")
check(CW.RecipeOnAH(6662) == 500000, "the recipe costs 50g, its cheapest (got " .. tostring(CW.RecipeOnAH(6662)) .. ")")
-- your own listing isn't one you can buy
Marketwright.AH.Deliver("item", 6662, { { price = 400000, qty = 1, own = true }, { price = 500000, qty = 1 } }, true)
Advance(0.5)
check(CW.RecipeOnAH(6662) == 500000, "not your own at 40g (got " .. tostring(CW.RecipeOnAH(6662)) .. ")")
-- only yours: none to buy
Marketwright.AH.Deliver("item", 6662, { { price = 400000, qty = 1, own = true } }, true)
Advance(0.5)
check(CW.RecipeOnAH(6662) == nil, "only yours listed: none to buy (got " .. tostring(CW.RecipeOnAH(6662)) .. ")")
print(fails == 0 and "RECIPE PRICE OK" or ("RECIPE PRICE FAILS " .. fails))
