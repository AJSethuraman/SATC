-- Guild sync holds its messages while the chat server is away, and backs off when a send fails
dofile(TEST_ROOT .. "/stubs.lua")
local failures = 0
local function check(cond, msg) if not cond then failures = failures + 1 print("FAIL: " .. msg) end end
C_ChatInfo = C_ChatInfo or {}
C_ChatInfo.RegisterAddonMessagePrefix = function() return true end
SENT, RESULT = {}, 0
C_ChatInfo.SendAddonMessage = function(prefix, msg) if RESULT == 0 then SENT[#SENT + 1] = msg end return RESULT end
function IsInGuild() return true end
C_EncodingUtil = { CompressString = function(s) return s end, EncodeBase64 = function(s) return s end, DecodeBase64 = function(s) return s end, DecompressString = function(s) return s end }
for _, f in ipairs({ "Marketwright.lua", "Kit.lua", "AH.lua", "Inventory.lua", "Sync.lua", "Recipes.lua", "Crafters.lua", "History.lua", "Settings.lua" }) do
  assert(loadfile(MW_ROOT .. "/" .. f))("Marketwright", {})
end
local MW = Marketwright
FireEvent("ADDON_LOADED", "Marketwright")
FireEvent("PLAYER_LOGIN")
Advance(0.1)
SENT = {}
FireEvent("CHAT_SERVER_DISCONNECTED")
MW.Sync.Send("T", "test", function() return string.rep("x", 600) end)
Advance(5)
check(#SENT == 0, "nothing goes out while the chat server is away")
FireEvent("CHAT_SERVER_RECONNECTED")
Advance(5)
check(#SENT == 0, "a moment's wait after it's back")
Advance(10)
check(#SENT > 0, "then it goes (sent " .. #SENT .. ")")
-- a failed send: held, tried again later, not lost
SENT = {}
RESULT = 9
MW.Sync.Send("T", "test2", function() return string.rep("y", 300) end)
Advance(2)
check(MW.Sync.Paused(), "a failed send: waiting")
RESULT = 0
Advance(35)
check(#SENT > 0, "the same message goes once it can")
print(failures == 0 and "MW PAUSE OK" or ("MW PAUSE FAILS " .. failures))
