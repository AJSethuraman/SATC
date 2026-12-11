-- Sharing over the guild channel (Sync.lua), four faults found in review, 11 Dec 2026:
--   1. the Forge's figures ("soon") were queued into the middle of a set of prices partway out: a silence past the
--      90 seconds a guildmate keeps an unfinished message, so the part they had was dropped and the rest was no use
--   2. a piece given up on after three failed sends left the rest of its message going out, and said to be out
--   3. after a hello, a guildmate's prices still coming in didn't count as "someone else sent it": everyone sent theirs
--   4. a second hello or a reply made a timer still waiting forget what had been heard since the first
dofile(TEST_ROOT .. "/stubs.lua")
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
C_EncodingUtil = { CompressString = function(s) return s end, EncodeBase64 = function(s) return s end, DecodeBase64 = function(s) return s end, DecompressString = function(s) return s end }
local sent, refuse = {}, nil
C_ChatInfo = C_ChatInfo or {}
C_ChatInfo.RegisterAddonMessagePrefix = function() return true end
C_ChatInfo.SendAddonMessage = function(prefix, text)
  if refuse and refuse(text) then return 5 end
  sent[#sent + 1] = { text = text, at = GetTime() }
  return 0
end
function IsInGuild() return true end
for _, f in ipairs({ "Marketwright.lua", "Kit.lua", "AH.lua", "Inventory.lua", "Sync.lua", "Recipes.lua", "Crafters.lua", "History.lua", "Charts.lua", "Settings.lua" }) do
  assert(loadfile(MW_ROOT .. "/" .. f))("Marketwright", {})
end
local MW = Marketwright
FireEvent("ADDON_LOADED", "Marketwright")
FireEvent("PLAYER_LOGIN")
Advance(60)
local S = MW.Sync
local function kindOf(t) return t:match("^%d+:%d+:%d+:(%a)") end
-- the pieces of one kind that went out: how many, the longest wait between two of them, when the last went
local function went(kind)
  local id, n, gap, last
  for _, m in ipairs(sent) do
    local i, k = m.text:match("^(%d+):1:%d+:(%a)")
    if k == kind then id = i end
  end
  for _, m in ipairs(sent) do
    if id and m.text:match("^(%d+):") == id then
      n = (n or 0) + 1
      if last then gap = math.max(gap or 0, m.at - last) end
      last = m.at
    end
  end
  return n or 0, gap or 0, last
end

-- 1. the figures wait for what is partway out, and still go ahead of what hasn't started
sent = {}
S.SendLater("P", "partway", function() return string.rep("p", 238 * 100) end)
S.SendLater("Q", "waiting", function() return string.rep("q", 238 * 20) end)
Advance(30)
local nP = went("P")
check(nP > 10 and nP < 100, "the first is partway out (got " .. nP .. " of 100)")
S.SendSoon("F", "figures", function() return string.rep("f", 238 * 200) end)
Advance(400)
local n, gap, lastP = went("P")
check(n == 101, "all of what was partway out went (got " .. n .. ")")
check(gap < 90, "with no silence in the middle of it that a guildmate would drop it for (got " .. gap .. " seconds)")
local firstF, firstQ
for _, m in ipairs(sent) do
  if m.text:match("^%d+:1:%d+:F") then firstF = m.at end
  if m.text:match("^%d+:1:%d+:Q") then firstQ = m.at end
end
check(firstF and lastP and firstF >= lastP, "the figures after the last of it")
check(firstF and firstQ and firstF < firstQ, "and still ahead of what hadn't started")
-- what's small and wanted now still goes ahead of something partway out
sent = {}
S.SendLater("P", "partway2", function() return string.rep("p", 238 * 40) end)
Advance(15)
S.Send("K", "small", function() return "now" end)
Advance(60)
local kAt
local _, _, lastP2 = went("P")
for _, m in ipairs(sent) do if kindOf(m.text) == "K" then kAt = m.at end end
check(kAt and lastP2 and kAt < lastP2, "something small still goes ahead of what's partway out")

-- 2. a piece that can't be sent: the rest of its message isn't sent either, and it isn't said to be out
for _, last in ipairs({ false, true }) do
  sent = {}
  local out, tries = 0, 0
  local stuck = last and "^%d+:11:11:" or "^%d+:3:11:"
  refuse = function(t) if t:match(stuck) then tries = tries + 1 return true end end
  S.SendSoon("F", "stuck" .. tostring(last), function() return string.rep("f", 238 * 11 - 5) end, function() out = out + 1 end)
  S.SendLater("P", "next" .. tostring(last), function() return "short" end)
  Advance(300)
  local nF = went("F")
  check(tries == 3, "tried three times (got " .. tries .. ")")
  check(nF == (last and 10 or 2), "nothing more of it after the piece given up on (got " .. nF .. " sent)")
  check(out == 0, "not said to be out (got " .. out .. ")")
  check(went("P") == 1, "what's behind it still goes")
  refuse = nil
  check(S.Busy() == 0, "nothing left waiting (got " .. S.Busy() .. ")")
end
-- one that goes: still said to be out, once
local out = 0
S.SendSoon("F", "fine", function() return string.rep("f", 238 * 3) end, function() out = out + 1 end)
Advance(30)
check(out == 1, "one that all went is said to be out (got " .. out .. ")")

-- 3 and 4. a hello, and who answers it
local m = MW.I.Market()
m.items, m.scanAt, m.auctions, m.itemCount, m.from = "2589:20:5:20", MW.I.Now() - 600, 1, 1, MW.Me()
local key = MW.MarketKey()
local function hear(sender, text) FireEvent("CHAT_MSG_ADDON", "Marketwright1", text, "GUILD", sender) end
local function hello(sender, kind, has) hear(sender, "1:1:1:" .. (kind or "H") .. key .. "\t" .. (has or 0) .. "\t1\n") end
-- Bob's prices, the same scan as ours, in `total` pieces
local function bobs(id, total, scanAt)
  local body = "S" .. key .. "\t" .. scanAt .. "\t1\t1\tBob Smith\n2589:20:5:20"
  local size = math.ceil(#body / total)
  local parts = {}
  for i = 1, total do parts[i] = id .. ":" .. i .. ":" .. total .. ":" .. body:sub((i - 1) * size + 1, i * size) end
  return parts
end
local function ours() return (went("S")) end

-- control: nobody else has it, so ours goes
Advance(700) sent = {}
hello("New Guy")
Advance(20)
check(ours() > 0, "nobody else sent their prices: ours go (got " .. ours() .. ")")

-- a guildmate's are coming in, begun after the hello: ours wait, and aren't sent once theirs are all in
Advance(700) sent = {}
hello("New Guy")
local parts = bobs(4100, 40, m.scanAt)
for i = 1, #parts do Advance(1) hear("Bob Smith", parts[i]) end
check(ours() == 0, "a guildmate's prices were coming in: ours waited (got " .. ours() .. " sent)")
Advance(60)
check(ours() == 0, "theirs are in and no older: ours aren't sent (got " .. ours() .. ")")

-- theirs stops partway: ours go, once it's been dropped
Advance(700) sent = {}
hello("New Guy")
parts = bobs(4200, 40, m.scanAt)
for i = 1, 5 do Advance(1) hear("Bob Smith", parts[i]) end
Advance(40)
check(ours() == 0, "still waiting on theirs (got " .. ours() .. ")")
Advance(120)
check(ours() > 0, "theirs stopped partway: ours go (got " .. ours() .. ")")

-- theirs turns out older than ours: ours go
Advance(700) sent = {}
hello("New Guy")
parts = bobs(4300, 10, m.scanAt - 3600)
for i = 1, #parts do Advance(1) hear("Bob Smith", parts[i]) end
Advance(30)
check(ours() > 0, "theirs was older: ours go (got " .. ours() .. ")")

-- one that began before the hello doesn't hold ours (the newcomer missed its start)
Advance(700) sent = {}
parts = bobs(4400, 40, m.scanAt)
for i = 1, 3 do Advance(1) hear("Bob Smith", parts[i]) end
hello("New Guy")
for i = 4, 20 do Advance(1) hear("Bob Smith", parts[i]) end
check(ours() > 0, "one begun before the hello: ours don't wait for it (got " .. ours() .. ")")
for i = 21, 40 do Advance(1) hear("Bob Smith", parts[i]) end

-- 4. heard since the hello, then a second hello and a reply before the moment's up: still heard
Advance(700) sent = {}
hello("New Guy")
Advance(0.5)
for _, p in ipairs(bobs(4500, 1, m.scanAt)) do hear("Bob Smith", p) end
Advance(0.5)
hello("Other Guy", "h", m.scanAt)   -- someone who has these prices already answers the hello too
Advance(20)
check(ours() == 0, "a reply after a guildmate's prices: what was heard isn't forgotten (got " .. ours() .. " sent)")
-- and what was heard before a hello doesn't count for it: that newcomer wasn't there
Advance(700) sent = {}
for _, p in ipairs(bobs(4600, 1, m.scanAt)) do hear("Bob Smith", p) end
Advance(30)
hello("Late Guy")
Advance(20)
check(ours() > 0, "prices heard before a hello don't count for it (got " .. ours() .. ")")
print(fails == 0 and "FIX MWSHARE SYNC OK" or ("FIX MWSHARE SYNC FAILS " .. fails))
