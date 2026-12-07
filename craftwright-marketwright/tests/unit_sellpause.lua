-- Listing at the auction house: our sweeps and searches wait while its Sell tab is open, and for 10 seconds after the
-- game says "You're doing that too fast", so your post goes through. And gear the game hasn't loaded yet still counts
-- as one to a bag slot: 103 pants at 3c under a vendor's price each aren't a flip, however much they add up to.
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[101] = { name = "Linen Cloth", icon = 8, stack = 20, sell = 100 }
ITEMS[103] = { name = "Iron Bar", icon = 7, stack = 20, sell = 200 }
ITEMS[106] = { name = "Light Leather Pants", icon = 7, sell = 500, slot = "INVTYPE_LEGS" }   -- not loaded: no stack size
ITEMS[107] = { name = "Hefty Battlehammer", icon = 7, sell = 900, slot = "INVTYPE_2HWEAPON" }
ITEMS[108] = { name = "Heavy Shot", icon = 7, sell = 1, slot = "INVTYPE_AMMO" }
C_Item.GetItemInfoInstant = function(id) local i = ITEMS[id] if i then return id, "", "", i.slot or "", i.icon end end
C_AuctionHouse = C_AuctionHouse or {}
C_AuctionHouse.GetItemKeyInfo = function(key) return { isCommodity = (ITEMS[key.itemID] and ITEMS[key.itemID].stack or 1) > 1 } end
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
CraftwrightDB.autoRefresh = false
FireEvent("PLAYER_LOGIN")
local FL = Marketwright.Flips
FL.DB().on = true   -- vendor flips: off until turned on
FL.DB().flipMinGear = 100   -- gear at 1s each, as these were written for
Advance(0.1)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local MW, S = Marketwright, FL.S
check(FL.StackSize(106) == 1 and FL.StackSize(107) == 1, "gear not loaded yet: one to a bag slot")
check(FL.StackSize(108) == nil, "ammo stacks: not known, not one")
check(FL.StackSize(103) == 20, "loaded: the game's own figure")
local m = MW.I.Market()
local T0 = GetServerTime() - 600
-- the last scan: 103 pants, each 3c under what a vendor pays; 4 hammers, each 3s under
local lines = { "key,count,buyout,minBid,timeLeft,owner", "101,20,3000,0,4,", "103,20,8000,0,4," }
for _ = 1, 103 do lines[#lines + 1] = "106,1,497,0,4," end
for _ = 1, 4 do lines[#lines + 1] = "107,1,600,0,4," end
m.prev = { t = T0, enc = "csv", veryLong = 4, data = table.concat(lines, "\n") }
m.items = "101,150,20,150\n103,400,20,400\n106,497,103,497\n107,600,4,600"
m.scanAt, m.auctions, m.itemCount = T0, 4, 4
MW.I.ResetItems()
for id in pairs(ITEMS) do FL.SellPrice(id) end
local SWEEPS, ENDS, sweeping = 0, 0, false
MW.AH.Sweep = function() SWEEPS = SWEEPS + 1 sweeping = true return true end
MW.AH.Sweeping = function() return sweeping and GetTime() or nil end
MW.AH.SweepEnd = function() ENDS = ENDS + 1 sweeping = false end
MW.AH.LastSweep = function() return nil end
-- the auction house's window, its Sell tab hidden
AuctionHouseFrame = CreateFrame("Frame")
AuctionHouseFrame:SetPoint("TOPLEFT")   -- the game places its own windows
AuctionHouseFrame.CommoditiesSellFrame = CreateFrame("Frame", nil, AuctionHouseFrame)
AuctionHouseFrame.ItemSellFrame = CreateFrame("Frame", nil, AuctionHouseFrame)
AuctionHouseFrame.CommoditiesSellFrame:SetAllPoints()
AuctionHouseFrame.ItemSellFrame:SetAllPoints()
AuctionHouseFrame.CommoditiesSellFrame:Hide()
AuctionHouseFrame.ItemSellFrame:Hide()
CW.UI.Show() Advance(0.1)
FireEvent("AUCTION_HOUSE_SHOW") Advance(1.5)
FL.UI.Render() Advance(0.1)
for _ = 1, 30 do Advance(0.1) end
-- the flip list: the hammers, not the pants
local pants, hammers
for _, r in ipairs(FL.FlipRows()) do if r.id == 106 then pants = r elseif r.id == 107 then hammers = r end end
check(hammers and hammers.n == 4 and hammers.profit == 4 * 300, "4 hammers, 3s each: a flip (got " .. tostring(hammers and hammers.profit) .. ")")
check(not pants, "103 pants at 3c each: not a flip, a key press each (got " .. tostring(pants and pants.profit) .. ")")
check(SWEEPS == 1 and sweeping, "a sweep is going")
check(not FL.Selling() and FL.UI.WatchStatus().text ~= "Paused while you list", "buying: not paused")
-- the Sell tab: the sweep stops, nothing more is asked
AuctionHouseFrame.ItemSellFrame:Show()
check(FL.Selling(), "the Sell tab is open")
AHCALLS = {}
S.flipHot = { [103] = GetTime() }
for _ = 1, 30 do Advance(0.5) FL.PumpFlipWatch() end
check(ENDS == 1 and not sweeping, "the sweep under way stops (got " .. ENDS .. ")")
check(SWEEPS == 1, "no new sweep while listing (got " .. SWEEPS .. ")")
check(#AHCALLS == 0, "no searches while listing (got " .. #AHCALLS .. ")")
check(FL.UI.WatchStatus().text == "Paused while you list", "it says so (got '" .. FL.UI.WatchStatus().text .. "')")
-- back to buying: going again
AuctionHouseFrame.ItemSellFrame:Hide()
for _ = 1, 4 do Advance(0.5) FL.PumpFlipWatch() end
check(AHCALLS[1] and AHCALLS[1][1] == "search", "back to buying: searches go again")
-- "You're doing that too fast": 10 seconds of quiet
sweeping = true
AHCALLS = {}
S.flipHot = { [103] = GetTime() }
FireEvent("UI_ERROR_MESSAGE", 1, "You're doing that too fast")
check(not sweeping, "too fast: the sweep stops")
for _ = 1, 16 do Advance(0.5) FL.PumpFlipWatch() end
check(#AHCALLS == 0, "too fast: no searches for a while (got " .. #AHCALLS .. ")")
for _ = 1, 6 do Advance(0.5) FL.PumpFlipWatch() end
check(#AHCALLS > 0, "then they go again")
-- away from the auction house, the same words do nothing
FireEvent("AUCTION_HOUSE_CLOSED") Advance(0.1)
S.bgQuiet = nil
FireEvent("UI_ERROR_MESSAGE", 1, "You're doing that too fast")
check(not S.bgQuiet, "not at the auction house: nothing")
print(fails == 0 and "SELL PAUSE OK" or ("SELL PAUSE FAILS " .. fails))
