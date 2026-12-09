-- Vendor supplies (Craftwright's Book: Plan.Supply, Plan.Vendor, RecordMerchant): salt and the like are priced at what
-- a vendor charges, known before you've ever opened that vendor. The owner, 8 Dec 2026: "why would we pull salt for
-- instance from the AH when the vendor will almost always have the best price". Only what a vendor keeps without
-- limit, for your faction (CW.DATA.supply); and WoW Forever's merchant window read as it gives it (C_MerchantFrame).
dofile(TEST_ROOT .. "/stubs.lua")
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
REAL_BOOK = true
PROF = { name = "Tailoring", rank = 40, max = 75, open = false }
function GetProfessionInfo(i) return PROF.name, 136249, PROF.rank, PROF.max, 0, 0, 2948 end
KNOWN = { [2385] = true }
C_SpellBook = { IsSpellKnown = function(spell) return KNOWN[spell] or false end }
ITEMS[2996] = { name = "Bolt of Linen Cloth", icon = 2, stack = 20, sell = 40 }
ITEMS[2320] = { name = "Coarse Thread", icon = 3, stack = 20, sell = 3 }
ITEMS[4289] = { name = "Salt", icon = 3, stack = 20, sell = 12 }
ITEMS[2589] = { name = "Linen Cloth", icon = 3, stack = 20, sell = 13 }
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
CraftwrightDB.autoRefresh = false
FireEvent("PLAYER_LOGIN")
Advance(0.1)
local B = CW.Book
local Plan = B.Plan
local MW = Marketwright
-- the list: thread for both factions, salt for the Alliance's vendors only (as a test), linen bolts for the Horde's;
-- linen cloth has a price in the game's table but no vendor keeps it
CW.DATA.supply = { [2320] = "AH", [4289] = "A", [2996] = "H" }
CW.DATA.buy = { [2320] = 10, [4289] = 50, [2996] = 4, [2589] = 100 }

---------------------------------------------------------------------------------------------------------------------
-- Known before any visit

local FACTION = "Horde"
UnitFactionGroup = function() return FACTION end
check(Plan.Vendor(2320) == 10 and CW.Vendor(2320) == 10, "thread: a vendor's 10c, never having opened one")
check(Plan.Vendor(2996) == 4, "the Horde's vendors keep linen bolts")
check(Plan.Vendor(4289) == nil, "salt only from the Alliance's: not for the Horde")
check(Plan.Vendor(2589) == nil, "a price in the game's table, but no vendor keeps it: none")
check(Plan.Vendor(12345) == nil, "nothing known: none")
FACTION = "Alliance"
check(Plan.Vendor(4289) == 50 and Plan.Vendor(2996) == nil and Plan.Vendor(2320) == 10, "an Alliance character: salt, not bolts")
FACTION = nil
check(Plan.Vendor(4289) == 50 and Plan.Vendor(2996) == 4, "faction not known yet: either")
FACTION = "Horde"
check(Plan.Supply(2320) and not Plan.Supply(4289) and not Plan.Supply(2589), "Plan.Supply says which")
-- how it's priced and bought elsewhere
check(CW.Fresh(2320) == "vendor", "a vendor's price is always fresh")
local cost, n, kind = CW.BuyCost(2320, 7)
check(cost == 70 and n == 7 and kind == "vendor", "7 thread from a vendor: 70c")
check(CW.Profit.BuyPrice(2320) == 10 and select(2, CW.Profit.BuyPrice(2320)) == "vendor", "the money list prices it at the vendor's")
do
  local realItem, TYP = Marketwright.Item, nil
  Marketwright.Item = function(id) if id == 2320 and TYP then return TYP - 2, 40, TYP end return nil, 0 end
  TYP = 6
  local each, from = CW.Profit.BuyPrice(2320)
  check(each == 6 and from == "ah", "a few dozen at 6c on the auction house, 10c at a vendor: the auction house's (got " .. tostring(each) .. ")")
  TYP = 10
  each, from = CW.Profit.BuyPrice(2320)
  check(each == 10 and from == "vendor", "the same: the vendor's")
  TYP = 30
  each, from = CW.Profit.BuyPrice(2320)
  check(each == 10 and from == "vendor", "30c listed: the vendor's 10c")
  TYP = nil
  Marketwright.Item = realItem
end

---------------------------------------------------------------------------------------------------------------------
-- WoW Forever's merchant window: C_MerchantFrame.GetItemInfo, a table, and no GetMerchantItemInfo

local oldInfo, oldId = GetMerchantItemInfo, GetMerchantItemID
GetMerchantItemInfo, GetMerchantItemID = nil, nil
local SHOP = {
  { id = 2320, price = 9, stackCount = 1, numAvailable = -1 },            -- thread: 9c here (a reputation discount)
  { id = 2678, price = 10, stackCount = 5, numAvailable = -1 },           -- spices: 10c for 5
  { id = 4603, price = 80, stackCount = 1, numAvailable = 3 },            -- fish: 3 left
  { id = 5000, price = 500, stackCount = 1, numAvailable = -1, hasExtendedCost = true },   -- paid in tokens
  { id = 5001, price = 0, stackCount = 1, numAvailable = -1 },            -- free
  { id = 6289, price = 40, stackCount = 1, numAvailable = 0 },            -- fish: sold out for now
}
C_MerchantFrame = {
  GetNumItems = function() return #SHOP end,
  GetItemInfo = function(i)
    local m = SHOP[i]
    if not m then return nil end
    return { name = "x", price = m.price, stackCount = m.stackCount, numAvailable = m.numAvailable, isPurchasable = true,
             hasExtendedCost = m.hasExtendedCost or false }
  end,
  GetItemLink = function(i) return SHOP[i] and ("|cffffffff|Hitem:" .. SHOP[i].id .. "::::::::|h[x]|h|r") end,
}
local got = B.RecordMerchant()
local d = CW.DB()
check(got == 4, "four kept: thread, spices, two fish (got " .. tostring(got) .. ")")
check(d.vendor and d.vendor[2320] == 9 and d.vendor[2678] == 2, "what this merchant asks, one each: thread 9c, spices 2c")
check(Plan.Vendor(2320) == 9, "what a merchant asked comes first: 9c, not the list's 10c")
check(Plan.Vendor(2678) == 2, "spices: a merchant had them without limit")
check(d.vendor[4603] == nil and d.vendorLimited and d.vendorLimited[4603] == 80, "fish: only 3 left, so not a supply")
check(Plan.Vendor(4603) == nil and Plan.VendorLimited(4603) == 80, "not priced as a vendor's, but kept")
check(d.vendor[6289] == nil and d.vendorLimited[6289] == 40, "sold out for now: still one with a limit")
check(d.vendor[5000] == nil and d.vendor[5001] == nil, "paid in tokens, or free: not kept")
-- the old way, where a client has it
GetMerchantItemInfo, GetMerchantItemID = oldInfo, oldId
local cmf = C_MerchantFrame
C_MerchantFrame = nil
MERCHANT = { { id = 2321, price = 100, stack = 1 } }
check(B.RecordMerchant() == 1 and d.vendor[2321] == 100, "a client with GetMerchantItemInfo: kept as before")
C_MerchantFrame = cmf
GetMerchantItemInfo, GetMerchantItemID = nil, nil
-- a merchant with a few left doesn't undo one with no limit; one with no limit clears the few
SHOP = { { id = 2320, price = 12, stackCount = 1, numAvailable = 2 }, { id = 4603, price = 75, stackCount = 1, numAvailable = -1 } }
B.RecordMerchant()
check(d.vendor[2320] == 9 and not (d.vendorLimited[2320]), "thread with 2 left here: still a supply at 9c")
check(d.vendor[4603] == 75 and d.vendorLimited[4603] == nil, "fish with no limit here: now a supply")
-- bought at the merchant: found by Forever's window
FireEvent("MERCHANT_SHOW") Advance(0.1)
local i, each = CW.MerchantIndex(4603)
check(i == 2 and each == 75, "found in Forever's merchant window to buy (got " .. tostring(i) .. ")")
check(CW.MerchantIndex(9999) == nil, "one it doesn't sell: none")
FireEvent("MERCHANT_CLOSED") Advance(0.1)
GetMerchantItemInfo, GetMerchantItemID = oldInfo, oldId
C_MerchantFrame = nil
-- the merchant window's events keep them
MERCHANT = { { id = 3371, price = 20, stack = 5 } }
FireEvent("MERCHANT_SHOW")
check(d.vendor[3371] == 4, "opening a merchant keeps its prices (got " .. tostring(d.vendor[3371]) .. ")")

---------------------------------------------------------------------------------------------------------------------
-- Marketwright's tooltip: the vendor's price, in yellow when the auction house asks more

local realItem = MW.Item
local LOW = {}
MW.Item = function(id) local l = LOW[id] if l then return l, 50, l end return nil, 0 end
local function rows(id) return CW.Profit.TipRows(id) or {} end
local r = rows(2320)
check(r[1] and r[1][1] == "Vendor" and r[1][2] == "9c" and r[1][3] == nil, "Vendor 9c, plain with none listed (got " .. tostring(r[1] and r[1][2]) .. ")")
LOW[2320] = 30
r = rows(2320)
check(r[1][2] == "9c, under the auction house" and r[1][3] == "warn", "the auction house at 30c: says the vendor's is under it, in yellow")
LOW[2320] = 8
r = rows(2320)
check(r[1][2] == "9c" and r[1][3] == nil, "the auction house cheaper: plain")
check(#rows(2589) == 0, "no vendor keeps it, nothing crafts it: no rows")
MW.Item = realItem

---------------------------------------------------------------------------------------------------------------------
-- Marketwright's resell: the vendor is a seller with no end

local R = MW.Resell
local function L(p, q) return { price = p, qty = q } end
-- usually 1s: 20 at 2c, then 1s; a vendor keeps it at 9c
local p = R.Plan({ L(2, 20), L(100, 300) }, 100, { step = 1, vendor = 9 })
check(p and p.wall == 9 and p.relist == 8 and p.vendor and p.wallQty == nil, "relisted a copper under the vendor's 9c, not the 1s (got "
  .. tostring(p and p.relist) .. ")")
p = R.Plan({ L(2, 20), L(5, 10), L(100, 300) }, 100, { step = 1, vendor = 9 })
check(p and p.n == 30 and p.wall == 9 and p.top == 5, "the 5c ones under the vendor's are bought too (got " .. tostring(p and p.n) .. ")")
check(R.Plan({ L(9, 20), L(100, 300) }, 100, { step = 1, vendor = 9 }) == nil, "at the vendor's price: nothing to make")
check(R.Plan({ L(12, 20), L(100, 300) }, 100, { step = 1, vendor = 9 }) == nil, "over the vendor's: never bought")
p = R.Plan({ L(2, 20), L(6, 5), L(100, 300) }, 100, { step = 1, vendor = 9 })
check(p and (p.n == 20 or p.n == 25) and p.wall <= 9, "a seller under the vendor stays the wall when that pays best")
p = R.Plan({ L(2, 20), L(100, 300) }, 100, { step = 1 })
check(p and p.relist == 99 and not p.vendor, "no vendor: relisted under the 1s as before")
-- Gyrochronatom, 8 Dec 2026: usually 9s 27c, all 340 listed at 8s 55c to 8s 68c, a vendor at 30s. Nobody to relist
-- under, so no plan; it was 340 to relist at 29s 99c
local gyro = { L(855, 169), L(860, 39), L(861, 6), L(863, 18), L(868, 108) }
p = R.Plan(gyro, 927, { step = 1, vendor = 3000 })
check(p == nil, "a vendor far over the usual price isn't a price to relist at (got " .. tostring(p and p.relist) .. ")")
p = R.Plan(gyro, 927, { step = 1, vendor = 1100 })
check(p and p.vendor and p.relist == 1099, "a vendor under the top still is (got " .. tostring(p and p.relist) .. ")")
-- R.Opts asks Craftwright
check(R.Vendor(2320) == 9 and R.Opts(2320).vendor == 9 and R.Opts(2589).vendor == nil, "Marketwright asks Craftwright for the vendor's price")
local tl = {}
for _, x in ipairs(R.TipLines({ plan = R.Plan({ L(2, 20), L(100, 300) }, 100, { step = 1, vendor = 9 }), known = {} })) do tl[x[1]] = x[2] end
check(tl["Next up at 9c"] == "a vendor, no limit", "the tooltip: next up is a vendor (got " .. tostring(tl["Next up at 9c"]) .. ")")

print(fails == 0 and "unit_vendor_supply OK" or ("unit_vendor_supply: " .. fails .. " failed"))
