-- A guildmate's scan coming in: a line in chat saying so (once), and /mw says whose scan the prices are from
dofile(TEST_ROOT .. "/stubs.lua")
local failures = 0
local function check(cond, msg) if not cond then failures = failures + 1 print("FAIL: " .. msg) end end
C_ChatInfo = C_ChatInfo or {}
C_ChatInfo.RegisterAddonMessagePrefix = function() return true end
C_ChatInfo.SendAddonMessage = function() return 0 end
function IsInGuild() return true end
C_EncodingUtil = { CompressString = function(s) return s end, EncodeBase64 = function(s) return s end, DecodeBase64 = function(s) return s end, DecompressString = function(s) return s end }
for _, f in ipairs({ "Marketwright.lua", "Kit.lua", "AH.lua", "Inventory.lua", "Sync.lua", "Recipes.lua", "Crafters.lua", "History.lua", "Charts.lua", "Settings.lua" }) do
  assert(loadfile(MW_ROOT .. "/" .. f))("Marketwright", {})
end
local MW = Marketwright
FireEvent("ADDON_LOADED", "Marketwright")
FireEvent("PLAYER_LOGIN")
Advance(0.1)
local function send(from, scanAt, n)
  local body = "S" .. table.concat({ MW.MarketKey(), scanAt, 900, n, from }, "\t") .. "\n2589,20,40,22\n2840,90,500,100"
  FireEvent("CHAT_MSG_ADDON", "Marketwright1", "7:1:1:" .. body, "GUILD", from)
end
local function said(text) for _, p in ipairs(PRINTS) do if p:find(text, 1, true) then return p end end end
PRINTS = {}
send("Bob-Forever", SERVER - 120, 7087)
local line = said("Bob's scan")
check(line and line:find("Bob's scan from 2 min ago came in: 7087 items, prices now from it.", 1, true), "a line when Bob's scan comes in (got " .. tostring(line) .. ")")
check(MW.Item(2589) == 20, "and its prices are used")
PRINTS = {}
send("Bob-Forever", SERVER - 120, 7087)
send("Ann-Forever", SERVER - 120, 7087)   -- Ann passing Bob's on: the same scan
check(not said("came in"), "the same scan again: no second line")
PRINTS = {}
send("Ann-Forever", SERVER - 3600, 7000)
line = said("Ann's scan")
check(line and line:find("are newer", 1, true), "an older one: says the prices stay (got " .. tostring(line) .. ")")
PRINTS = {}
SlashCmdList.MARKETWRIGHT("status")
check(said("(Bob's)"), "/mw: the prices are from Bob's scan")
print(failures == 0 and "MW SAID OK" or ("MW SAID FAILS " .. failures))
