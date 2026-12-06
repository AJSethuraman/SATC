-- Feedback from guildmates, in game (Marketwright/Record.lua). The owner, 6 Dec 2026: "why can't the addons themselves
-- collect feedback". /mw feedback <text> holds the note on the sender's copy until the collector (the owner's, with
-- the Forge's add-on) is heard, sends it over guild sync, and drops it only when the collector says it has it. The
-- collector keeps it once, says it in chat, and lists it with /mw feedback. New sync kinds (B, b): copies from before
-- don't hear them, and nothing they send or read changed (guild-addons/CLAUDE.md, "keep sharing working").
dofile(TEST_ROOT .. "/stubs.lua")
local failures = 0
local function check(cond, msg) if not cond then failures = failures + 1 print("FAIL: " .. msg) end end

C_ChatInfo = C_ChatInfo or {}
C_ChatInfo.RegisterAddonMessagePrefix = function() return true end
C_ChatInfo.SendAddonMessage = function() return 0 end
function IsInGuild() return true end
C_AddOns = C_AddOns or {}
C_AddOns.GetAddOnMetadata = function(a, f)
  if f == "Version" and a == "Marketwright" then return "1.1.1" end
  if f == "Version" and a == "Craftwright" then return "1.0.1" end
end

-- a guildmate's copy: no Forge add-on
MarketwrightBrain = nil
for _, f in ipairs({ "Marketwright.lua", "Kit.lua", "AH.lua", "Inventory.lua", "Sync.lua", "Record.lua", "Recipes.lua", "Crafters.lua", "History.lua", "Settings.lua" }) do
  assert(loadfile(MW_ROOT .. "/" .. f))("Marketwright", {})
end
local MW = Marketwright
local R = MW.Record
local SENT, HANDLER, CHAT = {}, {}, {}
local register = MW.Sync.Register
MW.Sync.Register = function(kind, fn) HANDLER[kind] = fn return register(kind, fn) end
MW.Sync.Send = function(kind, key, make) SENT[#SENT + 1] = { kind = kind, key = key, text = make() } end
MW.Sync.SendLater = function(kind, key, make) SENT[#SENT + 1] = { kind = kind, key = key, text = make() } end
MW.Sync.On = function() return true end
FireEvent("ADDON_LOADED", "Marketwright")
MarketwrightDB.autoScan = false
FireEvent("PLAYER_LOGIN")
Advance(0.1)
MW.ChatFrame = function() return { AddMessage = function(_, l) CHAT[#CHAT + 1] = l end } end
local function sent(k)
  local out = {}
  for _, x in ipairs(SENT) do if x.kind == k then out[#out + 1] = x end end
  return out
end
local function said(pat) for _, l in ipairs(CHAT) do if l:find(pat) then return l end end end
local function slash(s) CHAT = {} SlashCmdList.MARKETWRIGHT(s) end

check(HANDLER.B and HANDLER.b, "the two new kinds are listened for")
for _, k in ipairs({ "S", "P", "D", "H", "h", "K", "X", "x", "f", "F", "C", "R", "G" }) do
  check(k ~= "B" and k ~= "b", "B and b are not a kind already in use (" .. k .. ")")
end

-- how to use it
slash("feedback")
check(said("/mw feedback <") and not R.Collector(), "no text: how to use it")
slash("help")
check(said("/mw feedback <text>"), "listed with the other commands")

-- no collector heard: held, nothing sent
SENT = {}
slash("feedback  The tooltip|r is wrong\tagain  ")
check(said("saved and sends itself"), "no collector heard: says it waits")
local held = MarketwrightDB.notes
check(held and #held == 1, "held on this copy")
local n1 = held[1]
check(n1.text == "The tooltip|r is wrong again", "the text, trimmed, a tab made a space (got [" .. tostring(n1.text) .. "])")
check(n1.by == MW.Me() and n1.t == SERVER, "who and when")
check(n1.v == "Marketwright 1.1.1, Craftwright 1.0.1", "the add-ons' versions (got " .. tostring(n1.v) .. ")")
check(#SENT == 0, "nothing sent with no collector heard")

-- two in one second: each its own
slash("feedback second thought")
check(#held == 2 and held[2].t == SERVER + 1, "two in one second: each kept (got " .. tostring(held[2] and held[2].t) .. ")")

-- a long one: cut to NOTE_MAX
R.Note(string.rep("a", 1000))
check(#held[3].text == R.NOTE_MAX, "a long one: cut to " .. R.NOTE_MAX)
table.remove(held, 3)

-- the collector heard: both go
HANDLER.K("Boss", "another market")
check(#sent("B") == 0, "a collector for another market: not to them")
HANDLER.K("Boss", MW.MarketKey())
local B = sent("B")
check(#B == 2, "a collector: every held note goes (got " .. #B .. ")")
check(B[1] and B[1].text == SERVER .. "\t" .. MW.Me() .. "\tMarketwright 1.1.1, Craftwright 1.0.1\tThe tooltip|r is wrong again",
  "the note on the wire (got " .. tostring(B[1] and B[1].text) .. ")")
check(#held == 2, "still held until the collector says it has them")

-- with a collector heard, a new one goes at once
SENT = {}
slash("feedback third")
check(said("thanks, sent"), "a collector heard: sent")
check(#sent("B") == 3 and #held == 3, "sent with the ones still waiting")

-- "got it": only ours, only that one
HANDLER.b("Boss", "Someone Else\t" .. SERVER)
check(#held == 3, "someone else's 'got it': ours stay")
HANDLER.b("Boss", MW.Me() .. "\t" .. SERVER)
check(#held == 2 and held[1].text == "second thought", "got it: that one dropped")
HANDLER.b("Boss", MW.Me() .. "\t" .. (SERVER + 1))
HANDLER.b("Boss", MW.Me() .. "\t" .. held[1].t)
check(#held == 0, "all dropped once got (got " .. #held .. ")")

-- at most NOTES_HELD wait; the collector long gone: not sent
Advance(R.ANNOUNCE * 2 + 1)
SENT = {}
for i = 1, R.NOTES_HELD + 5 do R.Note("note " .. i) end
check(#held == R.NOTES_HELD and held[1].text == "note 6", "at most " .. R.NOTES_HELD .. " wait, the oldest go")
check(#SENT == 0, "the collector not heard for 20 minutes: kept, not sent")
slash("feedback")
check(said(R.NOTES_HELD .. " waiting to send"), "says how many wait")
-- a guildmate's copy ignores notes and "got it"s meant for a collector
HANDLER.B("Mate", SERVER .. "\tMate One\t\thi")
check(not MarketwrightDB.notesIn, "not a collector: a guildmate's note isn't kept")
MarketwrightDB.notes = nil

-- the collector's copy
MarketwrightBrain = { v = 1, collector = true }
R.Reset()
SENT, CHAT = {}, {}
local line = (SERVER - 7200) .. "\tMate One\tMarketwright 1.1.0\tthe flip button flashes"
HANDLER.B("Mate", line)
local got = MarketwrightDB.notesIn
check(got and #got == 1 and got[1].by == "Mate One" and got[1].text == "the flip button flashes"
  and got[1].v == "Marketwright 1.1.0" and got[1].from == "Mate", "kept")
check(said("feedback from Mate One %(Marketwright 1%.1%.0%): the flip button flashes"), "said in chat")
local b = sent("b")
check(#b == 1 and b[1].text == "Mate One\t" .. (SERVER - 7200), "and 'got it' back")
CHAT = {}
HANDLER.B("Mate", line)
check(#got == 1 and #CHAT == 0 and #sent("b") == 2, "the same again (our 'got it' lost): kept once, told again")
-- an older sender, or a blank name: still kept, under who sent it
HANDLER.B("Other", (SERVER - 60) .. "\t\t\tno versions")
check(#got == 2 and got[2].by == "Other" and got[2].v == "", "no name or versions: kept under the sender")
-- not a note: nothing
HANDLER.B("Other", "hello")
HANDLER.B("Other", "x\ty\tz\tw")
check(#got == 2, "not a note: nothing kept")

-- reading them
slash("feedback")
check(CHAT[1] and CHAT[1]:find("newest first %(2 of 2%)"), "listed (got " .. tostring(CHAT[1]) .. ")")
check(CHAT[2] and CHAT[2]:find("just now, Other: no versions") and CHAT[3] and CHAT[3]:find("2 hours ago, Mate One %(Marketwright 1%.1%.0%): the flip"),
  "newest first, when and who (got " .. tostring(CHAT[2]) .. " / " .. tostring(CHAT[3]) .. ")")
for i = 1, 12 do HANDLER.B("Other", (SERVER - 30 + i) .. "\tOther\t\tmore " .. i) end
slash("feedback")
check(#CHAT == 11 and CHAT[1]:find("10 of 14; /mw feedback all"), "10 shown, and how to see them all")
slash("feedback all")
check(#CHAT == 15, "all of them")

-- the collector's own: kept at once, nothing sent
SENT = {}
slash("feedback my own note")
check(said("kept") and got[#got].text == "my own note" and #SENT == 0, "the collector's own: kept, not sent")

-- at most NOTES_KEPT kept
for i = 1, R.NOTES_KEPT do HANDLER.B("Many", (SERVER + 100 + i) .. "\tMany\t\tn" .. i) end
check(#got == R.NOTES_KEPT and got[#got].text == "n" .. R.NOTES_KEPT, "the newest " .. R.NOTES_KEPT .. " kept")

print(failures == 0 and "FEEDBACK OK" or ("FEEDBACK FAILS " .. failures))
