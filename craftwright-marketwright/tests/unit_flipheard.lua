-- The flip sound once per flip. The owner, 5 Dec 2026: "i am hearing a notification, then the panel is unfrozen, 0
-- seconds ago updated, nothing changed. did i miss it??" The button relit after every watch search (the house busy,
-- then free) and a check a minute later found the same ones as new: each played it again. Now: heard when found, and
-- again only when more are listed under the vendor price than were heard, or on the next visit to the house.
dofile(TEST_ROOT .. "/stubs.lua")
ITEMS[103] = { name = "Iron Bar", icon = 7, stack = 20, sell = 200 }
local SOUNDS = {}
function PlaySound(s) SOUNDS[#SOUNDS + 1] = s end
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
CraftwrightDB.autoRefresh = false
FireEvent("PLAYER_LOGIN")
local FL = Marketwright.Flips
FL.DB().on = true   -- vendor flips: off until turned on
Advance(0.1)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local S = FL.S
FL.SellPrice(103)
local row = { kind = "flip", id = 103, sell = 200, low = 150, ord = 1 }
local function found(n)
  Advance(1.5)   -- past the one-a-second guard: what's tested is the rule, not that
  local before = #SOUNDS
  FL.FlipLive(row, "commodity", { { price = 150, qty = n } }, false, true)
  FL.FlipPing(row)
  return #SOUNDS - before
end
check(found(30) == 1, "found: the sound")
check(found(30) == 0, "the same 30 a minute later: none")
Advance(1.5)
local before = #SOUNDS
FL.FlipPing(row)
check(#SOUNDS == before, "the button lit again for it: none")
check(found(45) == 1, "more listed under: the sound")
check(found(10) == 0, "fewer (bought, or someone else got them): none")
check(found(20) == 1, "then more again: the sound")
-- none left, then some: news
FL.FlipLive(row, "commodity", {}, false, true)
row.gone = nil
check(found(5) == 1, "none, then some again: the sound")
-- the next visit to the house: heard again
FireEvent("AUCTION_HOUSE_CLOSED") Advance(0.1)
check(found(5) == 1, "after the house closed: the sound again")
-- settings' preview and other calls with no flip still play
Advance(1.5)
before = #SOUNDS
FL.FlipPing()
check(#SOUNDS == before + 1, "no flip named: plays")
print(fails == 0 and "FLIP HEARD OK" or ("FLIP HEARD FAILS " .. fails))
