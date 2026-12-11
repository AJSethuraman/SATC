-- Merchants' prices handed from Craftwright to Marketwright (Vendor.lua): copied once, and Craftwright's own left where
-- they were. An older Craftwright (from before 10 Dec 2026) still reads its own, and a newer Marketwright beside it
-- used to delete them at every login.
dofile(TEST_ROOT .. "/stubs.lua")
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
CraftwrightDB = { vendor = { [7005] = 82, [7007] = 40 }, vendorLimited = { [7006] = 300 } }
local CW = LoadAddon()
assert(loadfile(MW_ROOT .. "/Vendor.lua"))("Marketwright", {})
FireEvent("ADDON_LOADED", "Craftwright")
FireEvent("PLAYER_LOGIN")
Advance(0.1)
local V = Marketwright.Vendor
local d = MarketwrightDB
check(V.Price(7005) == 82 and V.Price(7007) == 40 and V.Limited(7006) == 300, "handed to Marketwright")
check(CraftwrightDB.vendor and CraftwrightDB.vendor[7005] == 82 and CraftwrightDB.vendor[7007] == 40
  and CraftwrightDB.vendorLimited and CraftwrightDB.vendorLimited[7006] == 300, "Craftwright's own copy is left where it was")
check(d.vendorHandedOver, "and the hand-over is marked done")

-- once: Marketwright sees a merchant with no limit on the fish and a new price for the thread; an older Craftwright's
-- stale copy at the next login changes nothing
d.vendor[7006], d.vendorLimited[7006] = 280, nil
d.vendor[7005] = 90
d.vendor[7007] = nil   -- (as if Marketwright had dropped it: a second hand-over would bring it back)
CraftwrightDB.vendorLimited[7008] = 55   -- an older Craftwright went on writing its own
V.HandOver()
check(V.Price(7005) == 90 and V.Price(7006) == 280 and V.Limited(7006) == nil, "what Marketwright has seen since stands")
check(V.Price(7007) == nil and V.Limited(7008) == nil, "handed over once, not again at each login")
check(CraftwrightDB.vendor[7005] == 82, "and Craftwright's copy is still its own")

-- a login without Craftwright's save is not the hand-over: it still happens when the save is there
d.vendorHandedOver, d.vendor, d.vendorLimited = nil, nil, nil
local keep = CraftwrightDB
CraftwrightDB = nil
V.HandOver()
check(d.vendorHandedOver == nil, "no Craftwright save: not marked done")
CraftwrightDB = keep
V.HandOver()
check(V.Price(7005) == 82 and d.vendorHandedOver, "the save there at a later login: handed over then")

print(fails == 0 and "unit_fix_mwflips_handover OK" or ("unit_fix_mwflips_handover FAILS " .. fails))
