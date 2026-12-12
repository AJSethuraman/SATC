-- The logs are kept across reloads and logins, with the date on each line and a line where each session starts, and
-- stay under their cap (Craftwright 3000 lines, Marketwright 2000).
dofile(TEST_ROOT .. "/stubs.lua")
C_AddOns = { GetAddOnMetadata = function(name) return name == "Craftwright" and "9.9.9" or "8.8.8" end }
local old = {}
for i = 1, 3500 do old[i] = "12-04 10:00:00 before " .. i end
CraftwrightDB = { log = old }
MarketwrightDB = { log = { "12-04 09:00:00 mw before" } }
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
FireEvent("PLAYER_LOGIN")
Advance(0.1)
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
local L = CraftwrightDB.log
check(L[1] == "12-04 10:00:00 before 501", "the oldest beyond 3000 dropped, the rest kept (got " .. tostring(L[1]) .. ")")
local start
for i, l in ipairs(L) do if l:find("=== session: Jesus Macy%-Forever, Craftwright 9.9.9 ===") then start = i end end
check(start == 3001, "a line marks the session's start (at " .. tostring(start) .. ")")
check(L[start]:find("^%d%d%-%d%d %d%d:%d%d:%d%d "), "each line has its date")
for i = 1, 1000 do CW.Log("line %d", i) end
check(#CraftwrightDB.log <= CW.LOG_KEEP + 300 and #CraftwrightDB.log >= CW.LOG_KEEP, "stays near its cap (" .. #CraftwrightDB.log .. ")")
check(CraftwrightDB.log[#CraftwrightDB.log]:find("line 1000$"), "the newest last")
check(#CW.LogLines() <= 450 and CW.LogLines()[#CW.LogLines()]:find("line 1000$"), "/craft log: this session's last lines")
-- Marketwright's
local M = MarketwrightDB.log
check(M[1] == "12-04 09:00:00 mw before", "Marketwright's earlier lines kept (got " .. tostring(M[1]) .. ")")
local ms
for _, l in ipairs(M) do if l:find("=== session: .-, Marketwright 8.8.8 ===") then ms = l end end
check(ms, "and its session line")
for i = 1, 2500 do Marketwright.Log("mw %d", i) end
check(#MarketwrightDB.log <= Marketwright.LOG_KEEP + 200 and #MarketwrightDB.log >= Marketwright.LOG_KEEP, "Marketwright's under its cap (" .. #MarketwrightDB.log .. ")")
check(MarketwrightDB.log[#MarketwrightDB.log]:find("mw 2500$"), "its newest last")
print(fails == 0 and "LOG KEEP OK" or ("LOG KEEP FAILS " .. fails))
