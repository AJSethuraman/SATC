-- Guildmates' characters, as their Marketwright last sent them (Marketwright/Crafters.lua), go by full names: WoW
-- Forever names everyone in full ("Ann Lee"), and an older copy sent its own line under the first name ("Ann").
-- Until 8 Dec 2026 that first-name entry was dropped only if the same first-name line came in again, which an
-- updated copy never sends: so it stayed beside the full one for good, and Craftwright's crafter list had the same
-- guildmate twice. The owner, 8 Dec 2026: "full names have to be used. that's how wow forever works. based is on
-- here twice for no real reason".
dofile(TEST_ROOT .. "/stubs.lua")
local failures = 0
local function check(cond, msg) if not cond then failures = failures + 1 print("FAIL: " .. msg) end end

C_ChatInfo = C_ChatInfo or {}
C_ChatInfo.RegisterAddonMessagePrefix = function() return true end
C_ChatInfo.SendAddonMessage = function() return 0 end
function IsInGuild() return true end

for _, f in ipairs({ "Marketwright.lua", "Kit.lua", "AH.lua", "Inventory.lua", "Sync.lua", "Recipes.lua", "Crafters.lua", "History.lua", "Settings.lua" }) do
  assert(loadfile(MW_ROOT .. "/" .. f))("Marketwright", {})
end
local MW = Marketwright
local C = MW.Crafters
local HANDLER = {}
local register = MW.Sync.Register
MW.Sync.Register = function(kind, fn) HANDLER[kind] = fn return register(kind, fn) end
MW.Sync.Send = function() end
MW.Sync.SendLater = function() end
MW.Sync.On = function() return true end
FireEvent("ADDON_LOADED", "Marketwright")
MarketwrightDB.autoScan = false
FireEvent("PLAYER_LOGIN")
Advance(0.1)
check(HANDLER.C, "the crafter list is registered with guild sync")

local function Names()
  local out = {}
  for _, c in ipairs(C.Guild()) do out[#out + 1] = c.name end
  return table.concat(out, ",")
end
local function Send(from, lines)
  HANDLER.C(from, MW.HomeKey() .. "\t1\n" .. table.concat(lines, "\n"))
end
C.Guild()   -- makes the store
local store = MarketwrightDB.guildCrafters[MW.HomeKey()]

-- what an older copy of Ann's left: her own line under her first name, from before full names
store.Ann = { by = "Ann Lee", at = 1, profs = { Alchemy = 150 }, known = {} }
store["Ann Lee"] = { by = "Ann Lee", at = 2, profs = { Alchemy = 225 }, known = {} }
-- another guildmate whose first name is also Ann, with a character of her own called just that, sent by her other
store["Ann Ray"] = { by = "Ann Ray", at = 2, profs = { Cooking = 75 }, known = {} }
store.Bo = { by = "Ann Ray", at = 2, profs = { Mining = 50 }, known = {} }

-- at once, before Ann sends anything: one Ann Lee, and the others kept
check(Names() == "Ann Lee,Ann Ray,Bo", "a guildmate's own first-name line is a stale copy, dropped (got " .. Names() .. ")")
check(store.Ann == nil, "and gone from what's saved")
check(store["Ann Lee"].profs.Alchemy == 225, "the full name's entry is the one kept")

-- an older copy still sends her own line under the first name: kept under the full name, once
Send("Ann Lee", { "Ann\tAlchemy=230\t2330" })
check(Names() == "Ann Lee,Ann Ray,Bo", "an older copy's first-name line goes under the full name (got " .. Names() .. ")")
check(store["Ann Lee"].profs.Alchemy == 230 and store["Ann Lee"].known[2330], "with what it sent")

-- Ann Ray's list now names her other character in full: the first-name one she sent before goes
Send("Ann Ray", { "Ann Ray\tCooking=80\t", "Bo Ray\tMining=60\t" })
check(Names() == "Ann Lee,Ann Ray,Bo Ray", "a character no longer in a guildmate's list is dropped (got " .. Names() .. ")")
check(store["Ann Ray"].profs.Cooking == 80, "her list taken")

-- one guildmate's list never drops another's characters
Send("Cy Dee", { "Cy Dee\tTailoring=100\t", "Zed Kay\tMining=10\t" })
check(Names() == "Ann Lee,Ann Ray,Bo Ray,Cy Dee,Zed Kay", "another guildmate's characters stay (got " .. Names() .. ")")

-- a sender named with a realm counts as the same guildmate
Send("Cy Dee-Forever", { "Cy Dee\tTailoring=105\t" })
check(store["Cy Dee"] and store["Cy Dee"].profs.Tailoring == 105 and store["Zed Kay"] == nil,
  "the same guildmate with a realm on the name: their list, and what's not in it now gone")

-- someone whose first name is another's whole name isn't taken for them
check(not C.OwnFirstName("Ann", "Annabel Lee") and C.OwnFirstName("Ann", "Ann Lee-Forever") and not C.OwnFirstName("Ann Lee", "Ann Lee"),
  "a first name is only the start of the full name, up to its space")

print(failures == 0 and "CRAFTER NAMES OK" or ("CRAFTER NAMES FAILS " .. failures))
