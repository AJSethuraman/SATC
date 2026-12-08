-- The Forge's figures go to the guild ahead of the prices and sales counts waiting to go, and behind what's small and
-- wanted now (Sync.SendSoon). 8 Dec 2026: a guildmate's hello had queued about 55 sets of sales counts, some 40
-- minutes of sending at a message a second, and the figures went to the back: a guildmate who logged off first never
-- got them. The owner: "how can i confirm i transmit my data to guildies? that way their MW has the forge info".
dofile(TEST_ROOT .. "/stubs.lua")
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
C_EncodingUtil = { CompressString = function(s) return s end, EncodeBase64 = function(s) return s end, DecodeBase64 = function(s) return s end, DecompressString = function(s) return s end }
local sent = {}
C_ChatInfo = C_ChatInfo or {}
C_ChatInfo.RegisterAddonMessagePrefix = function() return true end
C_ChatInfo.SendAddonMessage = function(prefix, text) sent[#sent + 1] = text return 0 end
function IsInGuild() return true end
for _, f in ipairs({ "Marketwright.lua", "Kit.lua", "AH.lua", "Inventory.lua", "Sync.lua", "Recipes.lua", "Crafters.lua", "History.lua", "Charts.lua", "Settings.lua" }) do
  assert(loadfile(MW_ROOT .. "/" .. f))("Marketwright", {})
end
local MW = Marketwright
FireEvent("ADDON_LOADED", "Marketwright")
FireEvent("PLAYER_LOGIN")
Advance(60)
local S = MW.Sync
check(S.SendSoon, "Sync.SendSoon is there")
-- the order the kinds go out in, each once, from here on
local function order()
  local o, seen = {}, {}
  for _, t in ipairs(sent) do
    local k = t:match("^%d+:%d+:%d+:(%a)")
    if k and not seen[k] and (k == "P" or k == "Q" or k == "F" or k == "K" or k == "J") then seen[k] = true o[#o + 1] = k end
  end
  return table.concat(o)
end
local long = string.rep("x", 238 * 30)     -- 30 messages' worth: half a minute of sending
sent = {}
local out = 0
S.SendLater("P", "counts", function() return long end)                         -- sales counts waiting to go
S.SendLater("Q", "more", function() return long end)
S.SendSoon("F", "figures", function() return long end, function() out = out + 1 end)   -- then a guildmate asks
S.Send("K", "small", function() return "now" end)                              -- and something small after that
Advance(20)
check(order() == "KF", "the small one first, then the figures, ahead of the counts (got " .. order() .. " after 20 seconds)")
check(out == 0, "not out yet: it says so only once the last of it is sent")
S.Send("J", "small2", function() return "now" end)                             -- small again, the figures partway out
Advance(100)
check(order() == "KFJPQ", "what's small still goes ahead of them; the counts after, in their order (got " .. order() .. ")")
check(out == 1, "told once they're all out (got " .. out .. ")")
-- every message of the figures went before the first of the counts
local lastF, firstP
for i, t in ipairs(sent) do
  local id, n, total = t:match("^(%d+):(%d+):(%d+):")
  if t:match("^%d+:1:%d+:F") then lastF = { id = id, total = total } end
  if t:match("^%d+:1:%d+:P") and not firstP then firstP = i end
end
local lastAt
for i, t in ipairs(sent) do
  local id, n, total = t:match("^(%d+):(%d+):(%d+):")
  if lastF and id == lastF.id and n == total then lastAt = i end
end
check(lastAt and firstP and lastAt < firstP, "all of the figures before the first of the counts (got " .. tostring(lastAt) .. ", " .. tostring(firstP) .. ")")
-- something small already waiting when the figures are queued: it still goes first
sent = {}
S.Send("K", "waiting", function() return string.rep("k", 238 * 12) end)       -- 12 messages: not all out at once
S.SendSoon("F", "behind", function() return "short" end)
Advance(30)
check(order() == "KF", "what's small and waiting goes before the figures (got " .. order() .. ")")
-- asked for again while partway out: again from the start once it's done, and told once, at the end of that
sent, out = {}, 0
S.SendSoon("F", "again", function() return long end, function() out = out + 1 end)
Advance(10)
S.SendSoon("F", "again", function() return long end, function() out = out + 10 end)
Advance(100)
check(out == 1, "sent again from the start for who missed the first part: told once, when that's out (got " .. out .. ")")
-- a done() that breaks doesn't stop the queue
sent = {}
S.SendSoon("F", "breaks", function() return "short" end, function() error("no") end)
S.SendLater("P", "after", function() return "short" end)
Advance(10)
check(order() == "FP", "one that errors: logged, and the next still goes (got " .. order() .. ")")
print(fails == 0 and "MW SOON OK" or ("MW SOON FAILS " .. fails))
