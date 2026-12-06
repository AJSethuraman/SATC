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
local FL = Marketwright.Flips
FL.DB().on = true   -- vendor flips: off until turned on
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local DB = FL.DB()

-- the default
local kit, name = FL.FlipSound()
check(kit == 12889 and name == "Alarm clock", "the default is the alarm clock (got " .. tostring(kit) .. " " .. tostring(name) .. ")")
SOUNDS, CHANNELS = {}, {}
FL.FlipPing()
check(SOUNDS[1] == 12889 and CHANNELS[1] == "Master", "a flip plays it on Master (got " .. tostring(SOUNDS[1]) .. ")")
FL.FlipPing()
check(#SOUNDS == 1, "not twice in a second (got " .. #SOUNDS .. ")")

-- a click: the next one, played
SOUNDS = {}
FL.NextFlipSound()
kit, name = FL.FlipSound()
check(kit == 8960 and name == "Ready check", "next is the ready check (got " .. tostring(name) .. ")")
check(SOUNDS[1] == 8960, "it plays when picked (got " .. tostring(SOUNDS[1]) .. ")")
check(DB.flipSoundKit == 8960, "saved")

-- right-click goes back
FL.NextFlipSound(true)
check(FL.FlipSound() == 12889, "back to the alarm clock")
-- back from the first is off
SOUNDS = {}
FL.NextFlipSound(true)
check(FL.FlipSound() == nil and DB.flipSound == false, "back from the first: off")
check(#SOUNDS == 0, "off plays nothing")
Advance(2)
FL.FlipPing()
check(#SOUNDS == 0, "off: no flip sound")
-- and on from off is the first
FL.NextFlipSound()
check(FL.FlipSound() == 12889 and DB.flipSound == nil, "on again at the first")

-- all the way round: every sound once, then off, then the first
local seen = {}
for i = 1, #FL.FLIP_SOUNDS do
  local _, n = FL.FlipSound()
  seen[#seen + 1] = n or "Off"
  FL.NextFlipSound()
end
check(FL.FlipSound() == nil, "after the last: off (got " .. table.concat(seen, ", ") .. ")")
FL.NextFlipSound()
check(FL.FlipSound() == 12889, "after off: the first")

-- a sound the game won't play: the map ping instead
REFUSE[12889] = true
SOUNDS = {}
Advance(2)
FL.FlipPing()
check(SOUNDS[1] == 12889 and SOUNDS[2] == 3175, "refused: the map ping instead (got " .. table.concat(SOUNDS, ",") .. ")")
-- a saved sound no longer in the list: the default
DB.flipSoundKit = 99999
check(FL.FlipSound() == 12889, "an unknown saved sound: the default")

-- the settings window builds with its sound row and fills it in without an error
DB.flipSoundKit = 18019
Marketwright.Settings.Show()
local shown
for _, fs in ipairs(FONTSTRINGS) do if fs.text == "Sound: Friend online" and fs:IsVisible() then shown = true end end
check(shown, "the settings show the sound chosen")

print(fails == 0 and "FLIP SOUND OK" or ("FLIP SOUND FAILS " .. fails))
