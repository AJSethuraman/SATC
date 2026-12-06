-- Errors in Marketwright's and Craftwright's own files, caught and sent to whoever makes them (Marketwright/Errors.lua).
-- The game's error handler is wrapped, and the one before is always called after (BugSack, the game's own window).
-- Only our files' errors are kept, each once with a count. Nothing in chat unless the notice is on. Sent to the
-- collector as kind E and kept until it answers e; the collector lists the same message from many guildmates as one.
-- New kinds: copies from before don't hear them (guild-addons/CLAUDE.md, "keep sharing working").
dofile(TEST_ROOT .. "/stubs.lua")
local failures = 0
local function check(cond, msg) if not cond then failures = failures + 1 print("FAIL: " .. msg) end end

C_ChatInfo = C_ChatInfo or {}
C_ChatInfo.RegisterAddonMessagePrefix = function() return true end
C_ChatInfo.SendAddonMessage = function() return 0 end
function IsInGuild() return true end
C_AddOns = C_AddOns or {}
C_AddOns.GetAddOnMetadata = function(a, f)
  if f == "Version" and a == "Marketwright" then return "1.1.2" end
  if f == "Version" and a == "Craftwright" then return "1.0.2" end
end

-- the game's error handler, with BugSack's (or the game's window) already in place
local PREV = {}
local handler = function(msg) PREV[#PREV + 1] = msg end
function geterrorhandler() return handler end
function seterrorhandler(fn) handler = fn end
STACK = ""
function debugstack() return STACK end

MarketwrightBrain = nil
for _, f in ipairs({ "Marketwright.lua", "Errors.lua", "Kit.lua", "AH.lua", "Inventory.lua", "Sync.lua", "Record.lua", "Recipes.lua",
                     "Crafters.lua", "History.lua", "Settings.lua" }) do
  assert(loadfile(MW_ROOT .. "/" .. f))("Marketwright", {})
end
local MW = Marketwright
local E, R = MW.Errors, MW.Record
check(E and handler == E.Handler, "the game's error handler is ours once the file loads")

-- an error before the saved file is read: held, and kept once it is
local OURS = "Interface/AddOns/Marketwright/Record.lua:12: attempt to index local 'x' (a nil value)"
STACK = '[string "@Interface/AddOns/Marketwright/Record.lua"]:12: in function `Foo\'\n'
  .. '[string "@Interface/AddOns/Marketwright/Marketwright.lua"]:40: in function <Interface/AddOns/Marketwright/Marketwright.lua:38>\n'
  .. '[string "=[C]"]: in function `pcall\''
handler(OURS)
check(PREV[1] == OURS, "the handler before still gets it")
check(not MarketwrightDB, "no saved file yet")

local SENT, HANDLER, CHAT = {}, {}, {}
local register = MW.Sync.Register
MW.Sync.Register = function(kind, fn) HANDLER[kind] = fn return register(kind, fn) end
MW.Sync.Send = function(kind, key, make) SENT[#SENT + 1] = { kind = kind, key = key, text = make() } end
MW.Sync.SendLater = function(kind, key, make) SENT[#SENT + 1] = { kind = kind, key = key, text = make(), later = true } end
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
local function said(pat) for _, l in ipairs(CHAT) do if l:find(pat, 1, true) then return l end end end
local function slash(s) CHAT = {} SlashCmdList.MARKETWRIGHT(s) end
local db = MarketwrightDB

check(HANDLER.E and HANDLER.e, "the two new kinds are listened for")
for _, k in ipairs({ "S", "P", "D", "H", "h", "K", "X", "x", "f", "F", "C", "R", "G", "B", "b" }) do
  check(k ~= "E" and k ~= "e", "E and e are not a kind already in use (" .. k .. ")")
end

local errs = db.errors
check(errs and #errs == 1, "held from before the saved file, kept once it was read (got " .. tostring(errs and #errs) .. ")")
local e1 = errs and errs[1] or {}
check(e1.msg == "Marketwright/Record.lua:12: attempt to index local 'x' (a nil value)", "the message, without Interface/AddOns (got "
  .. tostring(e1.msg) .. ")")
check(e1.kind == "error" and e1.n == 1 and e1.first == SERVER and e1.last == SERVER, "once, when")
check(e1.v == "Marketwright 1.1.2, Craftwright 1.0.2", "both add-ons' versions (got " .. tostring(e1.v) .. ")")
check(e1.stack and #e1.stack == 2 and e1.stack[1] == "Marketwright/Record.lua:12: in function `Foo'"
  and e1.stack[2]:find("^Marketwright/Marketwright.lua:40"), "a short stack: our lines, cleaned (got " .. tostring(e1.stack and e1.stack[1]) .. ")")
check(#CHAT == 0, "nothing in chat")

-- the same again: counted, not kept twice
SERVER = SERVER + 60
NOW = NOW + 1
handler(OURS)
check(#errs == 1 and e1.n == 2 and e1.last == SERVER and e1.first == SERVER - 60, "the same again: one, twice (got " .. #errs .. ", " .. tostring(e1.n) .. ")")
check(PREV[2] == OURS, "and the handler before has it too")

-- the same error naming another table: the same one
NOW = NOW + 1
handler("Interface/AddOns/Craftwright/Core.lua:9: bad table: 0x55d0c1a2 here")
NOW = NOW + 1
handler("Interface/AddOns/Craftwright/Core.lua:9: bad table: 0x7ff00b10 here")
check(#errs == 2 and errs[2].n == 2, "two tables, one error (got " .. #errs .. ")")
check(errs[2].msg:find("^Craftwright/Core.lua:9") ~= nil, "Craftwright's are ours too")

-- not ours: left alone, still passed on
local before = #PREV
NOW = NOW + 1
STACK = '[string "@Interface/AddOns/MarketwrightBrain/Brain.lua"]:3: in main chunk'
handler("Interface/AddOns/MarketwrightBrain/Brain.lua:3: oops")
NOW = NOW + 1
STACK = '[string "@Interface/AddOns/OtherAddon/X.lua"]:1: in main chunk'
handler("Interface/AddOns/OtherAddon/X.lua:1: oops")
check(#errs == 2, "another add-on's error (the Forge's included): not kept")
check(#PREV == before + 2, "but passed on")

-- the message doesn't name us, the stack does (backslashes, as older clients write them)
NOW = NOW + 1
STACK = "Interface\\AddOns\\Craftwright\\UI.lua:77: in function <Interface\\AddOns\\Craftwright\\UI.lua:70>"
handler("bad argument #1 to 'GetItemInfo'")
check(#errs == 3 and errs[3].msg == "bad argument #1 to 'GetItemInfo'" and errs[3].stack[1] == "Craftwright\\UI.lua:77: in function <Craftwright\\UI.lua:70>",
  "named only by its stack: kept (got " .. tostring(errs[3] and errs[3].stack[1]) .. ")")
STACK = ""

-- one of our own guards caught it: kept whatever it names
MW.FullNameFromRoster = function() error("roster went wrong") end
FireEvent("GUILD_ROSTER_UPDATE")
local g = errs[4]
check(g and g.msg:find("roster went wrong", 1, true) and g.stack[1] == "caught in GUILD_ROSTER_UPDATE",
  "an event handler's error, from Marketwright's own guard (got " .. tostring(g and g.stack and g.stack[1]) .. ")")
MW.FullNameFromRoster = function() end
check(#CHAT == 0, "still nothing in chat")

-- the notice: off by default, a line once per error when on
slash("errors notice")
check(db.errorNotice and said("when an error is caught: on"), "/mw errors notice turns it on")
CHAT = {}
NOW = NOW + 1
handler("Interface/AddOns/Marketwright/AH.lua:5: a pipe | here")
check(#CHAT == 1 and said("caught an error: Marketwright/AH.lua:5: a pipe || here. /mw errors"), "one line, the pipe made safe for chat (got "
  .. tostring(CHAT[1]) .. ")")
NOW = NOW + 1
handler("Interface/AddOns/Marketwright/AH.lua:5: a pipe | here")
check(#CHAT == 1, "not again for the same one")
slash("errors notice")
check(not db.errorNotice, "and off")

-- kept: the newest E.KEEP different ones
for i = 1, E.KEEP + 5 do
  SERVER = SERVER + 1
  NOW = NOW + 1
  handler("Interface/AddOns/Marketwright/Charts.lua:" .. i .. ": number " .. i)
end
check(#errs == E.KEEP, "at most " .. E.KEEP .. " kept (got " .. #errs .. ")")
local has1, hasLast = false, false
for _, x in ipairs(errs) do
  if x.msg == "Marketwright/Charts.lua:1: number 1" then has1 = true end
  if x.msg == "Marketwright/Charts.lua:" .. (E.KEEP + 5) .. ": number " .. (E.KEEP + 5) then hasLast = true end
end
check(hasLast and not has1, "the ones seen longest ago go")
-- an error seen again is newest again, so it stays
NOW = NOW + 1
SERVER = SERVER + 1
handler("Interface/AddOns/Marketwright/Charts.lua:10: number 10")
for i = 1, 5 do SERVER = SERVER + 1 NOW = NOW + 1 handler("Interface/AddOns/Marketwright/Charts.lua:x" .. i .. ": more " .. i) end
local kept10 = false
for _, x in ipairs(errs) do if x.msg == "Marketwright/Charts.lua:10: number 10" then kept10 = x.n == 2 end end
check(kept10, "one seen again stays, counted")

-- /mw errors: this copy's
slash("errors")
check(CHAT[1] and CHAT[1]:find("errors, newest first %(10 of %d+; /mw errors all%)"), "listed, newest first (got " .. tostring(CHAT[1]) .. ")")
check(said("just now, once: Marketwright/Charts.lua:x5: more 5"), "when, how many times, what")
check(said("waiting to send to whoever makes Marketwright"), "says they wait to send")
slash("errors all")
check(#CHAT > 30, "all of them")
slash("help")
check(said("/mw errors"), "listed with the other commands")

---------------------------------------------------------------------------------------------------------------------
-- to the collector
db.errors = {}
errs = db.errors
SENT = {}
NOW = NOW + 1
STACK = '[string "@Interface/AddOns/Marketwright/Sync.lua"]:99: in function `Got\''
handler("Interface/AddOns/Marketwright/Sync.lua:99: sync broke")
STACK = ""
Advance(E.SEND_EVERY + 1)
check(#sent("E") == 0, "no collector heard: nothing sent")
HANDLER.K("Boss", MW.MarketKey())
local out = sent("E")
check(#out == 1 and out[1].later, "a collector heard: sent, behind prices on their way")
local x = errs[1]
local want = x.id .. "\t" .. MW.Me() .. "\tMarketwright 1.1.2, Craftwright 1.0.2\terror\t1\t1\t" .. x.first .. "\t" .. x.last
  .. "\tMarketwright/Sync.lua:99: sync broke\nMarketwright/Sync.lua:99: in function `Got'"
check(out[1] and out[1].text == want, "on the wire (got " .. tostring(out[1] and out[1].text) .. ")")
-- a feedback note goes with any not yet answered, but not again within the minute
SENT = {}
slash("feedback the flip button")
check(#sent("B") == 1 and #sent("E") == 0, "a note: errors sent a moment ago aren't sent again with it")
-- unanswered: not sent again for a while by the minute's check
SENT = {}
Advance(E.SEND_EVERY + 1)
check(#sent("E") == 0, "not answered: not sent again at once")
-- the collector's "got it": only ours, only that one
HANDLER.e("Boss", "Someone Else\t" .. x.id .. "\t1")
check(not x.sentRev, "someone else's 'got it': not ours")
HANDLER.e("Boss", MW.Me() .. "\t" .. x.id .. "\t1")
check(x.sentRev == 1, "got it")
slash("errors")
check(not said("waiting to send"), "nothing waiting once got")
-- it happens again: the count goes when the collector next announces, not each minute
NOW = NOW + 1
handler("Interface/AddOns/Marketwright/Sync.lua:99: sync broke")
check(x.n == 2 and x.rev == 2, "counted again")
SENT = {}
Advance(E.SEND_EVERY + 1)
check(#sent("E") == 0, "a count that grew: not sent each minute")
-- a new one: sent within the minute
NOW = NOW + 1
handler("Interface/AddOns/Craftwright/Time.lua:3: new one")
Advance(E.SEND_EVERY + 1)
check(#sent("E") == 1 and sent("E")[1].text:find("Time.lua:3: new one", 1, true), "a new one: sent within the minute")
SENT = {}
HANDLER.K("Boss", MW.MarketKey())
local again = sent("E")
check(#again == 1 and again[1].text:find("\terror\t2\t2\t", 1, true), "the collector announces: the grown count goes, not the one sent a moment ago (got " .. #again .. ")")
HANDLER.e("Boss", MW.Me() .. "\t" .. x.id .. "\t1")
check(x.sentRev == 1, "an older 'got it' doesn't count for the newer count")
-- the collector long gone: nothing goes
Advance(R.ANNOUNCE * 2 + 1)
SENT = {}
NOW = NOW + 1
handler("Interface/AddOns/Craftwright/Time.lua:4: while away")
Advance(E.SEND_EVERY + 1)
check(#sent("E") == 0, "no collector heard lately: kept, not sent")
-- a guildmate's copy ignores reports meant for a collector
HANDLER.E("Mate", "1-1\tMate One\t\terror\t1\t1\t1\t1\tboom")
check(not db.errorsIn, "not a collector: a guildmate's report isn't kept")

---------------------------------------------------------------------------------------------------------------------
-- the collector's copy
MarketwrightBrain = { v = 1, collector = true }
R.Reset()
E.Reset()
db.errors = {}
SENT, CHAT = {}, {}
local base = SERVER - 3600
local function report(id, by, rev, n, msg, kind, stack)
  return table.concat({ id, by, "Marketwright 1.1.1", kind or "error", rev, n, base, base + n, msg }, "\t") .. (stack and ("\n" .. stack) or "")
end
HANDLER.E("Mate", report("100-1", "Mate One", 3, 3, "Marketwright/AH.lua:50: attempt to compare nil with number", nil, "Marketwright/AH.lua:50: in function `Buy'"))
HANDLER.E("Other", report("200-7", "Other Two", 1, 5, "Marketwright/AH.lua:50: attempt to compare nil with number"))
HANDLER.E("Third", report("300-2", "Third Three", 1, 1, "Craftwright/UI.lua:9: something else"))
local got = db.errorsIn
check(got and #got == 3 and got[1].by == "Mate One" and got[1].n == 3 and got[1].v == "Marketwright 1.1.1"
  and got[1].stack[1] == "Marketwright/AH.lua:50: in function `Buy'", "kept, each")
check(#CHAT == 0, "nothing in chat on the collector either")
local acks = sent("e")
check(#acks == 3 and acks[1].text == "Mate One\t100-1\t3", "and 'got it' back (got " .. tostring(acks[1] and acks[1].text) .. ")")
-- the same report again with an older count: kept as it was, answered with the newer
HANDLER.E("Mate", report("100-1", "Mate One", 2, 2, "Marketwright/AH.lua:50: attempt to compare nil with number"))
check(#got == 3 and got[1].n == 3 and sent("e")[4].text == "Mate One\t100-1\t3", "an older one again: the newer kept, answered with it")
HANDLER.E("Mate", report("100-1", "Mate One", 9, 9, "Marketwright/AH.lua:50: attempt to compare nil with number"))
check(#got == 3 and got[1].n == 9, "a newer count: taken")
-- not a report: nothing
HANDLER.E("Other", "hello")
HANDLER.E("Other", "1\tx\ty\tweird\t1\t1\t1\t1\tm")
check(#got == 3, "not a report: nothing kept")
-- the collector's own, and a recipe book check from a guildmate
NOW = NOW + 1
handler("Interface/AddOns/Marketwright/AH.lua:50: attempt to compare nil with number")
HANDLER.E("Mate", report("100-2", "Mate One", 1, 1, "Craftwright Tailoring: 212 checked, 3 differ", "check", "Bolt (1): not in the book"))
slash("errors")
check(CHAT[1] and CHAT[1]:find("errors, newest first %(2 of 2%)"), "the same message from three people: one line (got " .. tostring(CHAT[1]) .. ")")
local line = said("Marketwright/AH.lua:50: attempt to compare nil with number")
check(line and line:find("just now, 15 times, Jesus Macy, Mate One and 1 more:", 1, true), "how many times in all, and who (got " .. tostring(line) .. ")")
check(said("   Marketwright/AH.lua:50: in function `Buy'; Marketwright 1.1.1") or said("Marketwright 1.1.2"), "where, and the versions")
check(said("Third Three: Craftwright/UI.lua:9: something else"), "one person's, under their name")
check(said("recipe book, ") and said("Mate One: Craftwright Tailoring: 212 checked, 3 differ"), "the recipe book checks, by who")
-- a check carries the recipes it confirmed: kept apart from what it found, and counted toward Craftwright's total
HANDLER.E("Other", report("200-9", "Other Two", 1, 1, "Craftwright Mining: 18 checked, all match the book", "check", "#ok 2657,2658"))
HANDLER.E("Mate", report("100-2", "Mate One", 2, 1, "Craftwright Tailoring: 212 checked, 2 differ", "check", "Bolt (1): not in the book\n#ok 2385,1244431"))
local conf = E.Confirmed()
check(conf[2657] == "Other Two" and conf[2658] and conf[2385] == "Mate One" and conf[1244431], "the confirmed recipes, by who")
local xin
for _, k in ipairs(got) do if k.id == "100-2" then xin = k end end
check(xin and xin.ok == "2385,1244431" and #xin.stack == 1 and xin.stack[1] == "Bolt (1): not in the book", "the list isn't a finding")
HANDLER.E("Other", report("200-8", "Other Two", 1, 1, "Craftwright Cooking: 1 checked", "check", "#ok 12,abc"))
HANDLER.E("Other", report("200-7", "Other Two", 2, 5, "an error", nil, "#ok 13"))
check(not E.Confirmed()[12] and not E.Confirmed()[13], "a list that isn't numbers, or on an error: not counted")
-- this copy's own check: sent with its list, last; sent again only when the list grows
local mine = E.Report("book:Mining", "Craftwright Mining: 2 checked, all match the book", {}, "2657,2658")
check(mine and mine.ok == "2657,2658" and E.Text(mine):find("\n#ok 2657,2658$"), "sent with the list (got " .. tostring(mine and E.Text(mine)) .. ")")
local again = E.Report("book:Mining", "Craftwright Mining: 2 checked, all match the book", {}, "2657,2658")
check(again.rev == 1 and again.n == 2, "the same list again: not sent again")
again = E.Report("book:Mining", "Craftwright Mining: 2 checked, all match the book", {}, "2657,2658,2659")
check(again.rev == 2, "more confirmed: sent again")
check(E.Report("book:X", "m", {}, "1,x").ok == nil, "not numbers: no list")
check(not said("waiting to send"), "the collector sends nothing")
-- at most E.IN_KEEP kept
for i = 1, E.IN_KEEP + 5 do HANDLER.E("Many", report("9-" .. i, "Many", 1, 1, "x" .. i)) end
check(#got == E.IN_KEEP, "at most " .. E.IN_KEEP .. " kept from guildmates")
-- clear
slash("errors clear")
check(#db.errors == 0 and #db.errorsIn == E.IN_KEEP and said("Guildmates' are kept"), "clear: this copy's; guildmates' kept")
slash("errors clear all")
check(#db.errorsIn == 0 and said("cleared 0 caught here and " .. E.IN_KEEP .. " from guildmates"), "clear all")
slash("errors")
check(said("no errors caught, here or from guildmates."), "none")

---------------------------------------------------------------------------------------------------------------------
-- the settings window: an Errors button, and the notice box
MW.Settings.Show()
local win = _G.MarketwrightSettings
check(win.errors and win.errors.scripts.OnClick, "an Errors button")
slash("")
CHAT = {}
win.errors.scripts.OnClick(win.errors)
check(said("no errors caught"), "it lists them")
check(win.notice and win.notice.text and win.notice.text.text == "Say in chat when an error is caught", "the notice box, its words whole (got "
  .. tostring(win.notice and win.notice.text and win.notice.text.text) .. ")")
win.notice.scripts.OnClick(win.notice)
check(db.errorNotice, "ticking it turns the notice on")
win.notice.scripts.OnClick(win.notice)
check(not db.errorNotice, "and off")
check(win.mini.points[1] and -win.mini.points[1][3] + 20 <= win.h - 28, "every row still inside the window")

---------------------------------------------------------------------------------------------------------------------
-- BugGrabber stops add-ons replacing the handler: what it grabs comes through its callback
local fresh = {}
local blocked = function() end
handler = blocked
seterrorhandler = function() end
local cb
BugGrabber = { RegisterCallback = function(_, event, fn) if event == "BugGrabber_BugGrabbed" then cb = fn end end }
assert(loadfile(MW_ROOT .. "/Errors.lua"))("Marketwright", {})
local E2 = MW.Errors
check(cb ~= nil and handler == blocked, "the handler left as it is, BugGrabber's callback used")
db.errors = {}
if cb then
  cb("BugGrabber_BugGrabbed", { message = "Interface/AddOns/Craftwright/Core.lua:1: grabbed", stack = "" })
  cb("BugGrabber_BugGrabbed", { message = "Interface/AddOns/Other/A.lua:1: not ours", stack = "" })
end
check(#db.errors == 1 and db.errors[1].msg == "Craftwright/Core.lua:1: grabbed", "ours from BugGrabber kept, others not")
check(E2 ~= E and fresh, "")
BugGrabber = nil

print(failures == 0 and "CAUGHT ERRORS OK" or ("CAUGHT ERRORS FAILS " .. failures))
