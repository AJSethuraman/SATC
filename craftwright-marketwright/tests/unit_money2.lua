-- Chat lines in the SI tab; the money list's prices searched when no full scan can run; an old giant job dropped
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[2840] = { name = "Copper Bar", icon = 1, stack = 20, sell = 2 }
ITEMS[2853] = { name = "Copper Bracers", icon = 5, stack = 1, sell = 20 }
RECIPES[2663] = { spell = 2663, name = "Copper Bracers", skill = "Blacksmithing", item = 2853, makes = 1, reagents = { 2840, 2 }, yellow = 20, grey = 60, rank = 1 }
MARKET[2840] = 100; MARKET[2853] = 5000
KNOWN[2663] = true
-- chat tabs: General, Combat Log, SI
local siLines = {}
NUM_CHAT_WINDOWS = 3
function GetChatWindowInfo(i) return ({ "General", "Combat Log", "SI" })[i] end
ChatFrame3 = { AddMessage = function(_, line) siLines[#siLines + 1] = line end }
local CW = LoadAddon()
CraftwrightDB = { version = 5, job = { ["Jesus Macy-Forever"] = { spell = 2663, skill = "Blacksmithing", n = 847, done = 0 } } }
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
FireEvent("PLAYER_LOGIN")
Advance(0.1)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local said = table.concat(siLines, "\n")
check(said:find("ready", 1, true), "Craftwright's lines in the SI tab")
check(not CraftwrightDB.job["Jesus Macy-Forever"], "an 847-craft job dropped")
check(said:find("stopped making 847", 1, true), "and said so")
Marketwright.Say = nil
local before = #siLines
SlashCmdList.MARKETWRIGHT("chat")
check(#siLines > before and siLines[#siLines]:find("SI tab"), "Marketwright's too")
-- the AH opens, no full scan allowed: the money list's crafts and materials get searched
local MW = Marketwright
MW.CanScan = function() return false, 600 end
MW.SoldPerDay = function(id) if id == 2853 then return 6, 20 end end
MW.Item = function(id) if id == 2853 then return 5000, 30, 5000, CW.Now() - 60 elseif id == 2840 then return 90, 500, 100, CW.Now() - 60 end return nil, 0 end
-- your other characters as Hammerprice last read them: Marketwright still reads that record while it's installed
Hammerprice = Hammerprice or { Inventory = {} }
Hammerprice.Inventory.Characters = function() return { { guid = "Player-1", name = "Jesus Macy-Forever", rec = { crafting = { professions = { Blacksmithing = { rank = 60 } }, known = { [2663] = true } } } } } end
CraftwrightDB.target = { Blacksmithing = 20 }
PROF.rank, PROF.max = 60, 75
CW.UI.ShowMoney()
AHCALLS = {}
FireEvent("AUCTION_HOUSE_SHOW") Advance(1.2)
local rf = CW.S.refresh
check(rf and rf.money and rf.total == 2, "searching the bracers and the bars (got " .. tostring(rf and rf.total) .. ")")
for _ = 1, 30 do Advance(0.5) end
local searched = {}
for _, c in ipairs(AHCALLS) do if c[1] == "search" then searched[c[2]] = true end end
check(searched[2853] and searched[2840], "both searched")
print(fails == 0 and "MONEY2 OK" or ("MONEY2 FAILS " .. fails))
