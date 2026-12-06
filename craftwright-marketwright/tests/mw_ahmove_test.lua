-- The auction house window moves (MW.AHMove): drag it, and it opens where you left it, even though the game puts it
-- back in its own place each time it shows and whenever it lays its windows out again.
dofile(TEST_ROOT .. "/stubs.lua")
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
function hooksecurefunc(t, name, f)
  if type(t) == "string" then t, name, f = _G, t, name end
  local orig = t[name]
  t[name] = function(...) local r = { orig(...) } f(...) return unpack(r) end
end
C_ChatInfo = C_ChatInfo or {}
C_ChatInfo.RegisterAddonMessagePrefix = function() return true end
C_ChatInfo.SendAddonMessage = function() return 0 end
function IsInGuild() return false end
COMBAT = false
function InCombatLockdown() return COMBAT end

-- the game's window: where it puts it, and its layout of windows, which puts it there again
local AHF = CreateFrame("Frame", "AuctionHouseFrame", UIParent)
AHF:Hide()
local function GamePlaces() AHF:ClearAllPoints() AHF:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 16, -116) end
function UpdateUIPanelPositions() if AHF:IsShown() then GamePlaces() end end
-- dragging: the game moves it, then leaves it anchored to the screen where you let go
local DROP = { "TOPLEFT", UIParent, "TOPLEFT", 640, -220 }
function AHF:StartMoving() self.moving = true end
function AHF:StopMovingOrSizing() self.moving = nil self:ClearAllPoints() self:SetPoint(unpack(DROP)) end
local function Where() local p, _, rp, x, y = AHF:GetPoint(1) return p .. " " .. tostring(rp) .. " " .. x .. "," .. y end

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
local function Open() GamePlaces() AHF:Show() FireEvent("AUCTION_HOUSE_SHOW") Advance(0.1) end
local function Close() AHF:Hide() FireEvent("AUCTION_HOUSE_CLOSED") Advance(0.1) end

-- first time: the game's own place, and it can be dragged
Open()
check(Where() == "TOPLEFT TOPLEFT 16,-116", "first time: where the game puts it (got " .. Where() .. ")")
check(AHF.scripts.OnDragStart and AHF.scripts.OnDragStop, "it can be dragged")
AHF.scripts.OnDragStart(AHF)
check(AHF.moving, "a drag moves it")
AHF.scripts.OnDragStop(AHF)
local p = MarketwrightDB.ahPos
check(p and p[1] == "TOPLEFT" and p[2] == "TOPLEFT" and p[3] == 640 and p[4] == -220, "where you let go, kept")

-- another window opens and the game lays them out again: it stays where you put it
UpdateUIPanelPositions()
check(Where() == "TOPLEFT TOPLEFT 640,-220", "the game's layout doesn't move it back (got " .. Where() .. ")")

-- closed and opened again: where you left it, and dragging isn't set up twice
Close()
Open()
check(Where() == "TOPLEFT TOPLEFT 640,-220", "opened again: where you left it (got " .. Where() .. ")")
local n = 0
local hook = AHF.scripts.OnDragStop
AHF.StopMovingOrSizing = function(self) n = n + 1 self:ClearAllPoints() self:SetPoint(unpack(DROP)) end
AHF.scripts.OnDragStart(AHF) hook(AHF)
check(n == 1, "one drag, one stop: set up once (got " .. n .. ")")

-- a stop with no drag of ours (another add-on's) changes nothing kept
MarketwrightDB.ahPos = { "TOPLEFT", "TOPLEFT", 640, -220 }
DROP = { "CENTER", UIParent, "CENTER", 0, 0 }
AHF.scripts.OnDragStop(AHF)
check(MarketwrightDB.ahPos[3] == 640, "a stop that wasn't our drag: nothing kept")
DROP = { "TOPLEFT", UIParent, "TOPLEFT", 640, -220 }

-- in combat: not moved
COMBAT = true
AHF.moving = nil
AHF.scripts.OnDragStart(AHF)
check(not AHF.moving, "in combat: no drag")
COMBAT = false

-- Marketwright off: the game's place, and no drag
Close()
MW.SetOn(false)
Open()
check(Where() == "TOPLEFT TOPLEFT 16,-116", "Marketwright off: where the game puts it (got " .. Where() .. ")")
AHF.scripts.OnDragStart(AHF)
check(not AHF.moving, "Marketwright off: no drag")
MW.SetOn(true)

print(fails == 0 and "MW AHMOVE OK" or ("MW AHMOVE FAILS " .. fails))
