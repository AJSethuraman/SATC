-- Craftwright only acts with its window open: no arrow on its own while closed, closing ends the trip
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[2840] = { name = "Copper Bar", icon = 1, stack = 20, sell = 2 }
ITEMS[2853] = { name = "Copper Bracers", icon = 5, stack = 1, sell = 20 }
ITEMS[2880] = { name = "Weak Flux", icon = 2, stack = 20, sell = 25 }
RECIPES[2663] = { spell = 2663, name = "Copper Bracers", skill = "Blacksmithing", item = 2853, makes = 1, reagents = { 2840, 2, 2880, 1 }, yellow = 50, grey = 60, rank = 1 }
MARKET[2840] = 100; MARKET[2853] = 1
VENDOR[2880] = 10
KNOWN[2663] = true
QVENDORS[2880] = { 3365 }
QMODS.Townsfolk = QMODS.Townsfolk or {}
QMODS.Townsfolk.townsfolk = { Auctioneer = { 8001 }, Banker = { 8004 } }
QNPCS[8001] = { name = "Auctioneer Stampi", subName = "Auctioneer", spawns = { [1638] = { { 45.0, 55.0 } } }, friendlyToFaction = "H" }
QNPCS[3365] = { name = "Karolek", subName = "Trade Goods", spawns = { [1638] = { { 40.0, 60.0 } } }, friendlyToFaction = "H" }
local CW = LoadAddon()
CraftwrightDB = { version = 3, autoOpen = true, seen = true }   -- an older install that opened with the profession window
FireEvent("ADDON_LOADED", "Craftwright")
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
check(CraftwrightDB.autoOpen == false and CraftwrightDB.version >= 4, "the profession window no longer opens it")
CraftwrightDB.autoTravel = true
CraftwrightDB.target = { Blacksmithing = 60 }
FireEvent("PLAYER_LOGIN")
Advance(0.1)
CW.Replan() Advance(0.1)
PLAYER_X, PLAYER_Y = 500, 500
check(not CW.UI.Shown(), "starts closed")
Advance(8)
local a = CW.Action()
print("  closed: next is " .. tostring(a and a.label) .. ", route " .. tostring(CW.S.route ~= nil))
check(a and a.go, "there is somewhere to go")
check(not CW.S.route, "no arrow while the window is closed")
CW.UI.Show() Advance(3)
print("  open: route " .. tostring(CW.S.route and CW.S.route.kind))
check(CW.S.route, "open: the arrow starts")
CW.UI.Hide() Advance(0.1)
check(not CW.S.route, "closing ends the arrow")
Advance(15)
check(not CW.S.route, "and it stays off while closed")
-- stopped by hand: nothing starts by itself again, until you press the button for a trip
CW.UI.Show() Advance(3)
check(CW.S.route, "open again: the arrow starts")
CW.EndRoute(true) Advance(0.1)
check(CW.S.msg and CW.S.msg.text:find("No more trips on their own"), "said so")
Advance(15)
check(not CW.S.route, "stopped by hand: no trip starts by itself again")
local a2 = CW.Action()
if a2 and a2.go and a2.run then a2.run() end
Advance(0.1)
check(CW.S.route and not CW.S.autoOff, "the button for a trip: it goes, and trips start by themselves again")
print(fails == 0 and "OPEN OK" or ("OPEN FAILS " .. fails))
