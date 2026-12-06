-- The flip sound is a choice in settings: a click goes to the next sound and plays it, past the last is off. The
-- default is the alarm clock, not the map ping heard all over the game. A sound the game won't play falls back to the
-- map ping, so a flip is never silent by mistake.
dofile(TEST_ROOT .. "/stubs.lua")
local SOUNDS, CHANNELS, REFUSE = {}, {}, {}
function PlaySound(s, ch)
  SOUNDS[#SOUNDS + 1] = s CHANNELS[#CHANNELS + 1] = ch
  if REFUSE[s] then return false end
  return true, 1
end
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
CraftwrightDB.autoRefresh = false
FireEvent("PLAYER_LOGIN") Advance(0.1)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local DB = CraftwrightDB

-- the default
local kit, name = CW.FlipSound()
check(kit == 12889 and name == "Alarm clock", "the default is the alarm clock (got " .. tostring(kit) .. " " .. tostring(name) .. ")")
SOUNDS, CHANNELS = {}, {}
CW.FlipPing()
check(SOUNDS[1] == 12889 and CHANNELS[1] == "Master", "a flip plays it on Master (got " .. tostring(SOUNDS[1]) .. ")")
CW.FlipPing()
check(#SOUNDS == 1, "not twice in a second (got " .. #SOUNDS .. ")")

-- a click: the next one, played
SOUNDS = {}
CW.NextFlipSound()
kit, name = CW.FlipSound()
check(kit == 8960 and name == "Ready check", "next is the ready check (got " .. tostring(name) .. ")")
check(SOUNDS[1] == 8960, "it plays when picked (got " .. tostring(SOUNDS[1]) .. ")")
check(DB.flipSoundKit == 8960, "saved")

-- right-click goes back
CW.NextFlipSound(true)
check(CW.FlipSound() == 12889, "back to the alarm clock")
-- back from the first is off
SOUNDS = {}
CW.NextFlipSound(true)
check(CW.FlipSound() == nil and DB.flipSound == false, "back from the first: off")
check(#SOUNDS == 0, "off plays nothing")
Advance(2)
CW.FlipPing()
check(#SOUNDS == 0, "off: no flip sound")
-- and on from off is the first
CW.NextFlipSound()
check(CW.FlipSound() == 12889 and DB.flipSound == nil, "on again at the first")

-- all the way round: every sound once, then off, then the first
local seen = {}
for i = 1, #CW.FLIP_SOUNDS do
  local _, n = CW.FlipSound()
  seen[#seen + 1] = n or "Off"
  CW.NextFlipSound()
end
check(CW.FlipSound() == nil, "after the last: off (got " .. table.concat(seen, ", ") .. ")")
CW.NextFlipSound()
check(CW.FlipSound() == 12889, "after off: the first")

-- a sound the game won't play: the map ping instead
REFUSE[12889] = true
SOUNDS = {}
Advance(2)
CW.FlipPing()
check(SOUNDS[1] == 12889 and SOUNDS[2] == 3175, "refused: the map ping instead (got " .. table.concat(SOUNDS, ",") .. ")")
-- a saved sound no longer in the list: the default
DB.flipSoundKit = 99999
check(CW.FlipSound() == 12889, "an unknown saved sound: the default")

-- the settings window builds with its sound row and fills it in without an error
if CW.UI and CW.UI.ShowOpts then
  DB.flipSoundKit = 18019
  CW.UI.ShowOpts()
end

print(fails == 0 and "FLIP SOUND OK" or ("FLIP SOUND FAILS " .. fails))
