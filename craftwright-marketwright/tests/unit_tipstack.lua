-- A stackable item's tooltip adds what the stack comes to at the price shown (MW.TipStack). The owner, 10 Dec 2026:
-- "just add stack of 3 if it is a stackable item, no need to do the shift thing".
dofile(TEST_ROOT .. "/stubs.lua")
time = time or os.time
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
C_ChatInfo = C_ChatInfo or {}
C_ChatInfo.RegisterAddonMessagePrefix = function() return true end
C_ChatInfo.SendAddonMessage = function() return 0 end
function IsInGuild() return false end
for _, f in ipairs({ "Marketwright.lua", "Restore.lua", "Errors.lua", "Kit.lua", "AH.lua", "Inventory.lua", "Sync.lua",
                     "Record.lua", "Demand.lua", "Flips.lua", "History.lua", "Settings.lua" }) do
  assert(loadfile(MW_ROOT .. "/" .. f))("Marketwright", {})
end
local MW = Marketwright
FireEvent("ADDON_LOADED", "Marketwright")
MarketwrightDB.autoScan = false
FireEvent("PLAYER_LOGIN")
Advance(0.1)

ITEMS[14047] = { name = "Runecloth", icon = 1, stack = 20, sell = 100 }
ITEMS[4392] = { name = "Advanced Target Dummy", icon = 2, stack = 1, sell = 100 }
Seen(14047, { b = 150, q = 400, v = 200, t = MW.I.Now() })
Seen(4392, { b = 9000, q = 3, v = 9000, t = MW.I.Now() })

local tip, owner = {}, nil
local fakeTip = { AddDoubleLine = function(self, l, r) tip[#tip + 1] = l .. " | " .. r end,
                  AddLine = function(self, l) tip[#tip + 1] = l end,
                  GetOwner = function() return owner end }
local function Tip(id, name)
  tip = {}
  fakeTip.GetItem = function() return name, "|cffffffff|Hitem:" .. id .. "::::::::20:::::|h[" .. name .. "]|h|r" end
  GameTooltip.scripts.OnTooltipSetItem(fakeTip)
  return table.concat(tip, "\n")
end

local price = select(3, MW.Item(14047))
local function plain(s) return (s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
local t = Tip(14047, "Runecloth")
check(plain(t):find("  Stack of 20 | " .. MW.Money(price * 20), 1, true), "a full stack of 20 at the price shown, no Shift (got " .. t .. ")")
check(t:find("Stack of", 1, true) > t:find("Price |", 1, true), "under the price")
check(t:find("|cffc7c7cfs|r", 1, true), "the coins in their colours")
-- the stack hovered in your bags
BAGS[0] = BAGS[0] or {}
BAGS[0][3] = { itemID = 14047, stackCount = 7 }
owner = { GetBagID = function() return 0 end, GetID = function() return 3 end }
t = plain(Tip(14047, "Runecloth"))
check(t:find("  Stack of 7 | " .. MW.Money(price * 7), 1, true), "your stack of 7 (got " .. t .. ")")
BAGS[0][3] = { itemID = 2589, stackCount = 7 }
t = Tip(14047, "Runecloth")
check(t:find("Stack of 20", 1, true), "a slot holding something else: a full stack")
owner = nil
-- doesn't stack: nothing
t = Tip(4392, "Advanced Target Dummy")
check(not t:find("Stack of", 1, true), "an item that doesn't stack: no row")
-- turned off
SlashCmdList.MARKETWRIGHT("stack")
check(MarketwrightDB.tipStack == false, "/mw stack: off")
t = Tip(14047, "Runecloth")
check(not t:find("Stack of", 1, true), "off: no row")
SlashCmdList.MARKETWRIGHT("stack")
check(MarketwrightDB.tipStack ~= false, "/mw stack: on again")
-- coins: each letter in its colour
check(MW.CoinMoney(123456) == "12|cffffd700g|r 34|cffc7c7cfs|r", "gold and silver (got " .. MW.CoinMoney(123456) .. ")")
check(MW.CoinMoney(1234567) == "123|cffffd700g|r", "over 100g: gold only")

-- the setting
MW.Settings = MW.Settings
SlashCmdList.MARKETWRIGHT("")
local win = _G.MarketwrightSettings
check(win and win.stack and win.stack:Get() ~= false, "the settings window has it, ticked")

if fails > 0 then error(fails .. " check(s) failed") end
print("DONE")
