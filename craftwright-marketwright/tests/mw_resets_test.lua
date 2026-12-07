-- A floor bought out (MW.History.Looked / Reset): from one sweep to the next, half or more of what was listed gone at
-- once, far more than sells in that time, and the lowest at twice what it was. Shown in the item tooltip while the
-- price is still up. The owner, 6 Dec 2026, of Gyro-Shot: 11,000 at 30c bought and put back at 88c.
dofile(TEST_ROOT .. "/stubs.lua")
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
C_ChatInfo = C_ChatInfo or {}
C_ChatInfo.RegisterAddonMessagePrefix = function() return true end
C_ChatInfo.SendAddonMessage = function() return 0 end
function IsInGuild() return false end

for _, f in ipairs({ "Marketwright.lua", "Restore.lua", "Errors.lua", "Kit.lua", "AH.lua", "Inventory.lua", "Sync.lua",
                     "Record.lua", "Demand.lua", "Flips.lua", "Recipes.lua", "Crafters.lua", "History.lua", "Repair.lua",
                     "Charts.lua", "FlipsPanel.lua", "Settings.lua" }) do
  assert(loadfile(MW_ROOT .. "/" .. f))("Marketwright", {})
end
local MW = Marketwright
FireEvent("ADDON_LOADED", "Marketwright")
MarketwrightDB.autoScan = false
FireEvent("PLAYER_LOGIN")
Advance(0.1)
local H = MW.History
local GYRO, CLOTH, THIN, FAST = 10513, 14047, 7777, 2589
local NOW = {}   -- what the latest look says: { lowest, listed }
local realItem = MW.Item
MW.Item = function(id) local p = NOW[id] if p then return p[1], p[2], p[1], SERVER end return realItem(id) end
local PER = {}
local realSold = MW.SoldPerDay
MW.SoldPerDay = function(id) if PER[id] then return PER[id], 20 end return realSold(id) end

local T0 = SERVER
-- a sweep, then the next one 70 seconds on
H.Looked({ [GYRO] = { b = 30, q = 11000 }, [CLOTH] = { b = 100, q = 20000 }, [THIN] = { b = 50, q = 10 },
           [FAST] = { b = 20, q = 150 } }, T0)
PER[FAST] = 1000000   -- a million a day: 100 gone in 70 seconds is nothing for it
H.Looked({ [GYRO] = { b = 88, q = 400 }, [CLOTH] = { b = 100, q = 17000 }, [THIN] = { b = 120, q = 2 },
           [FAST] = { b = 45, q = 50 } }, T0 + 70)
NOW[GYRO], NOW[CLOTH], NOW[THIN], NOW[FAST] = { 88, 400 }, { 100, 17000 }, { 120, 2 }, { 45, 50 }
local r = H.Reset(GYRO)
check(r and r.from == 30 and r.to == 88 and r.gone == 10600 and r.before == 11000 and r.t == T0 + 70,
  "Gyro-Shot: 10,600 of 11,000 at 30c gone, 88c now (got " .. tostring(r and r.gone) .. ")")
check(H.Reset(CLOTH) == nil, "a count that wobbles, the price unchanged: nothing")
check(H.Reset(THIN) == nil, "8 gone of 10: under 50, nothing to say")
check(H.Reset(FAST) == nil, "100 gone of an item that sells a million a day: its normal pace")

-- the tooltip: a line under the price, in the warning colour
local tip, colour = {}, {}
local fakeTip = { AddDoubleLine = function(self, l, rt, _, _, _, r2) tip[#tip + 1] = l .. " | " .. rt colour[#tip] = r2 end,
                  AddLine = function(self, l) tip[#tip + 1] = l end,
                  GetItem = function() return "Mithril Gyro-Shot", "|Hitem:10513::|h[Mithril Gyro-Shot]|h" end }
local hook = GameTooltip.scripts.OnTooltipSetItem
hook(fakeTip)
local at
for i, l in ipairs(tip) do if l:find("^  Bought out | ") then at = i end end
check(at and tip[at] == "  Bought out | just now: " .. MW.Commas(10600) .. " at 30c", "the tooltip says so (got " .. table.concat(tip, " / ") .. ")")
check(at and tip[at - 1]:find("^  Price"), "under the price")
check(at and colour[at] == 1, "in the warning colour")

-- undercut back near where it was: the moment's over
NOW[GYRO] = { 40, 3000 }
check(H.Reset(GYRO) == nil, "back to 40c, under one and a half times 30c: not shown")
NOW[GYRO] = { 88, 400 }
check(H.Reset(GYRO) ~= nil, "up again: shown")
-- a day on: gone
SERVER = SERVER + 86400 + 71
check(H.Reset(GYRO) == nil, "a day on: not shown")
SERVER = T0

-- two looks far apart are a different story (sales over hours, a scan gap): nothing
H.Looked({ [CLOTH] = { b = 100, q = 20000 } }, T0 + 1000)
H.Looked({ [CLOTH] = { b = 300, q = 2000 } }, T0 + 1000 + 11 * 60)
NOW[CLOTH] = { 300, 2000 }
check(H.Reset(CLOTH) == nil, "11 minutes apart: not a buyout")
-- price doubled but only a third gone: nothing
H.Looked({ [CLOTH] = { b = 100, q = 20000 } }, T0 + 3000)
H.Looked({ [CLOTH] = { b = 300, q = 14000 } }, T0 + 3070)
check(H.Reset(CLOTH) == nil, "a third gone: not a buyout")
-- half gone but the price only up a half: nothing
H.Looked({ [CLOTH] = { b = 100, q = 20000 } }, T0 + 4000)
H.Looked({ [CLOTH] = { b = 150, q = 5000 } }, T0 + 4070)
NOW[CLOTH] = { 150, 5000 }
check(H.Reset(CLOTH) == nil, "the price up a half: not a buyout")
-- another auction house in between: its looks aren't this one's
local realKey = MW.MarketKey
H.Looked({ [CLOTH] = { b = 100, q = 20000 } }, T0 + 5000)
MW.MarketKey = function() return "Elsewhere-Neutral" end
H.Looked({ [CLOTH] = { b = 400, q = 100 } }, T0 + 5070)
MW.MarketKey = realKey
NOW[CLOTH] = { 400, 100 }
check(H.Reset(CLOTH) == nil, "a look at another auction house: not compared")

-- wired to the sweep: the house's list, as the game gives it
C_AuctionHouse = C_AuctionHouse or {}
C_AuctionHouse.GetItemKeyInfo = C_AuctionHouse.GetItemKeyInfo or function() return nil end
local DIRT = 5000
MW.NoteBrowse({ { itemKey = { itemID = DIRT }, totalQuantity = 900, minPrice = 10 } })
SERVER = SERVER + 70
MW.NoteBrowse({ { itemKey = { itemID = DIRT }, totalQuantity = 100, minPrice = 25 } })
NOW[DIRT] = { 25, 100 }
r = H.Reset(DIRT)
check(r and r.gone == 800 and r.from == 10, "from the sweep's own pages (got " .. tostring(r and r.gone) .. ")")
-- Marketwright off: it doesn't look
MW.SetOn(false)
MW.NoteBrowse({ { itemKey = { itemID = 5001 }, totalQuantity = 900, minPrice = 10 } })
SERVER = SERVER + 70
MW.NoteBrowse({ { itemKey = { itemID = 5001 }, totalQuantity = 100, minPrice = 25 } })
MW.SetOn(true)
NOW[5001] = { 25, 100 }
check(H.Reset(5001) == nil, "Marketwright off: nothing noted")

print(fails == 0 and "MW RESETS OK" or ("MW RESETS FAILS " .. fails))
