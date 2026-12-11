-- The record kept for the Forge (Marketwright/Record.lua), a repair of 11 Dec 2026: a guildmate's held sweep that
-- comes again after the collector's /reload (its "got it" was lost) isn't put in the outbox a second time while the
-- first is still there. Before, what had been taken was remembered for the session only, and the outbox is saved.
dofile(TEST_ROOT .. "/stubs.lua")
local failures = 0
local function check(cond, msg) if not cond then failures = failures + 1 print("FAIL: " .. msg) end end

C_ChatInfo = C_ChatInfo or {}
C_ChatInfo.RegisterAddonMessagePrefix = function() return true end
C_ChatInfo.SendAddonMessage = function() return 0 end
function IsInGuild() return true end
function GetRealZoneText() return "Orgrimmar" end
function GetSubZoneText() return "Valley of Strength" end
C_AuctionHouse = C_AuctionHouse or {}
C_AuctionHouse.IsThrottledMessageSystemReady = function() return true end
C_AuctionHouse.MakeItemKey = function(id) return { itemID = id, itemLevel = 0, itemSuffix = 0 } end
C_AuctionHouse.SendSearchQuery = function() end

MarketwrightBrain = { v = 1, collector = true }
for _, f in ipairs({ "Marketwright.lua", "Kit.lua", "AH.lua", "Inventory.lua", "Sync.lua", "Record.lua", "Recipes.lua", "Crafters.lua", "History.lua", "Settings.lua" }) do
  assert(loadfile(MW_ROOT .. "/" .. f))("Marketwright", {})
end
local MW = Marketwright
local R = MW.Record
local SENT, HANDLER = {}, {}
local register = MW.Sync.Register
MW.Sync.Register = function(kind, fn) HANDLER[kind] = fn return register(kind, fn) end
MW.Sync.Send = function(kind, key, make) SENT[#SENT + 1] = { kind = kind, key = key, text = make() } end
MW.Sync.SendLater = MW.Sync.Send
MW.Sync.SendSoon = MW.Sync.Send
MW.Sync.On = function() return true end
FireEvent("ADDON_LOADED", "Marketwright")
MarketwrightDB.autoScan = false
FireEvent("PLAYER_LOGIN")
Advance(0.1)
check(R.Collector(), "a collector")
local function batches(k)
  local out = {}
  for _, b in ipairs(MarketwrightDB.outbox.b) do if b.k == k then out[#out + 1] = b end end
  return out
end
local function acks() local n = 0 for _, x in ipairs(SENT) do if x.kind == "y" then n = n + 1 end end return n end
local HOME = MW.MarketKey()

local msg = "Bob-Forever\tw\t3\n" .. HOME .. "\t1700000500\tpart\t1\t2\n2589,50,400"
HANDLER.Y("Bob-Forever", msg)
check(#batches("w") == 1, "a guildmate's held sweep: in the outbox (got " .. #batches("w") .. ")")
-- a /reload: the session's memory is gone, the saved outbox isn't
R.Reset()
local a0 = acks()
HANDLER.Y("Bob-Forever", msg)
check(#batches("w") == 1, "the same one after a /reload: not in the outbox twice (got " .. #batches("w") .. ")")
check(acks() == a0 + 1, "and \"got it\" is said again (got " .. (acks() - a0) .. ")")
-- another of theirs, and the same number on another sweep (their saved file was wiped): kept
R.Reset()
HANDLER.Y("Bob-Forever", "Bob-Forever\tw\t4\n" .. HOME .. "\t1700000900\tpart\t1\t2\n2589,50,395")
check(#batches("w") == 2, "their next one: kept (got " .. #batches("w") .. ")")
R.Reset()
HANDLER.Y("Bob-Forever", "Bob-Forever\tw\t3\n" .. HOME .. "\t1700009999\tpart\t1\t2\n2589,50,390")
check(#batches("w") == 3, "number 3 again on another sweep: kept (got " .. #batches("w") .. ")")
R.Reset()
HANDLER.Y("Cat-Forever", "Cat-Forever\tw\t3\n" .. HOME .. "\t1700000500\tpart\t1\t2\n2589,50,400")
check(#batches("w") == 4, "another guildmate's number 3: kept (got " .. #batches("w") .. ")")
-- searches too
local q = "Bob-Forever\tq\t5\n" .. HOME .. "\t1700001000\n2589,1700001000,50,20"
HANDLER.Y("Bob-Forever", q)
R.Reset()
HANDLER.Y("Bob-Forever", q)
check(#batches("q") == 1, "held searches after a /reload: once (got " .. #batches("q") .. ")")
-- once the Forge has it and it's left the outbox, there's nothing here to know it by: taken again
R.Reset()
MarketwrightDB.outbox.b, MarketwrightDB.outbox.bytes = {}, 0
HANDLER.Y("Bob-Forever", msg)
check(#batches("w") == 1, "gone from the outbox, then heard after a /reload: taken (got " .. #batches("w") .. ")")
-- the batch itself reads as before (the mark is beside it, not in it)
local b = batches("w")[1]
local text = MW.I.Unpack(b.enc, b.data)
check(text == HOME .. "\t1700000500\tpart\t1\t2\n2589,50,400" and b.by == "Bob-Forever", "the batch's text and name: unchanged")

print(failures == 0 and "FIX MWAH HELDSAVED OK" or ("FIX MWAH HELDSAVED FAILS " .. failures))
