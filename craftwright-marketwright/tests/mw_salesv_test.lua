-- Sales counted before 0.6 dropped once; a guildmate's older counts skipped, their prices kept
dofile(TEST_ROOT .. "/stubs.lua")
local failures = 0
local function check(cond, msg) if not cond then failures = failures + 1 print("FAIL: " .. msg) end end
C_ChatInfo = C_ChatInfo or {}
C_ChatInfo.RegisterAddonMessagePrefix = function() return true end
C_ChatInfo.SendAddonMessage = function() return 0 end
function IsInGuild() return true end
C_EncodingUtil = { CompressString = function(s) return s end, EncodeBase64 = function(s) return s end, DecodeBase64 = function(s) return s end, DecompressString = function(s) return s end }
-- saved from 0.5: a day of sales and a pair
local key = "Forever-Horde"
MarketwrightDB = { markets = { [key] = { days = { [math.floor(SERVER / 86400)] = { h = 5, s = { [8068] = 40000 } } },
  spans = { { SERVER - 7200, SERVER - 3600, "The@1" } }, pairs = { ["The@1"] = { a = SERVER - 7200, b = SERVER - 3600, enc = "csv", data = "8068:40000" } },
  items = "8068,3,30000,3", scanAt = SERVER - 3600, scans = {}, searched = {}, hist = {} } } }
for _, f in ipairs({ "Marketwright.lua", "Kit.lua", "AH.lua", "Inventory.lua", "Sync.lua", "Recipes.lua", "Crafters.lua", "History.lua", "Charts.lua", "Settings.lua" }) do
  assert(loadfile(MW_ROOT .. "/" .. f))("Marketwright", {})
end
local MW = Marketwright
FireEvent("ADDON_LOADED", "Marketwright")
FireEvent("PLAYER_LOGIN")
PRINTS = {}
Advance(10)
local function said(text) for _, p in ipairs(PRINTS) do if p:find(text, 1, true) then return p end end end
local m = MW.I.Market()
check(MW.MarketKey() == key, "market key " .. tostring(MW.MarketKey()))
check(next(m.days) == nil and next(m.pairs) == nil and #m.spans == 0, "the old sales counts are gone")
check(m.items and m.scanAt, "prices kept")
check(said("sales counts were reset"), "says so once")
check(MarketwrightDB.salesV == 3, "marked done")
-- a guildmate's pair from an older Marketwright: skipped, said once
PRINTS = {}
local function pair(from, id, sold, v)
  local body = "P" .. table.concat({ key, id, SERVER - 5000, SERVER - 3000, from, v }, "\t") .. "\n" .. sold
  FireEvent("CHAT_MSG_ADDON", "Marketwright1", "9:1:1:" .. body, "GUILD", from)
end
pair("Bob-Forever", "Bob@1", "8068:6000", nil)
pair("Bob-Forever", "Bob@2", "8068:6000", nil)
check(next(m.days) == nil, "an older count: skipped")
check(m.skipPairs and m.skipPairs["Bob@1"] and m.skipPairs["Bob@2"], "remembered, so not asked for again")
local n = 0
for _, p in ipairs(PRINTS) do if p:find("Bob's Marketwright is older", 1, true) then n = n + 1 end end
check(n == 1, "says so once (got " .. n .. ")")
-- the same guildmate updated: counted
pair("Bob-Forever", "Bob@4", "8068:91", "2")   -- 0.6 counted lots bought in part, but not relists: skipped too
check(m.skipPairs["Bob@4"], "a 0.6 count: skipped")
pair("Bob-Forever", "Bob@3", "8068:91", "3")
local d = m.days[math.floor((SERVER - 3000) / 86400)]
check(d and d.s[8068] == 91, "a 0.7 count: added (got " .. tostring(d and d.s[8068]) .. ")")
check(m.pairs["Bob@3"] and m.pairs["Bob@3"].v == 3, "kept with its version, to pass on")
-- Cy's copy sends the listings that changed, not a count: counted here with this copy's rule
local function diff(from, id, prev, cur, a, b)
  local text = MW.DiffText(prev, cur, false)
  local body = "D" .. table.concat({ key, id, a, b, from, 4, 9 }, "\t") .. "\n" .. text
  FireEvent("CHAT_MSG_ADDON", "Marketwright1", "11:1:1:" .. body, "GUILD", from)
end
check(MW.DiffText({ [2589] = { 20, 2000, 4, "" } }, { [2589] = { 20, 2000, 4, "" } }, false) == "", "nothing changed: nothing to send")
diff("Cy-Forever", "Cy@1", { [8068] = { 6000, 18000, 4, "", 200, 600, 4, "" }, [2589] = { 20, 2000, 4, "" } },
     { [8068] = { 5909, 17727, 4, "", 200, 600, 4, "" }, [2589] = { 20, 2000, 4, "" } }, SERVER - 9000, SERVER - 7000)
local dd = m.days[math.floor((SERVER - 7000) / 86400)]
check(m.pairs["Cy@1"] and dd and dd.s[8068] and dd.s[8068] >= 91, "Cy's listings counted: 91 more shot (got " .. tostring(dd and dd.s[8068]) .. ")")
check(m.pairs["Cy@1"].v == MW.I.SALES_V, "counted with this copy's rule")
-- the same pair's count arriving after: not counted twice
local before = dd.s[8068]
pair("Cy-Forever", "Cy@1", "8068:91", "3")
check(dd.s[8068] == before, "the count after the listings: not counted again")
-- a count from an older rule first, then the listings: the listings count
pair("Dee-Forever", "Dee@1", "8068:6000", "2")
check(m.skipPairs["Dee@1"], "older count skipped")
diff("Dee-Forever", "Dee@1", { [8068] = { 6000, 18000, 4, "" } }, { [8068] = { 5000, 15000, 4, "" } }, SERVER - 20000, SERVER - 18000)
local d2 = m.days[math.floor((SERVER - 18000) / 86400)]
check(m.pairs["Dee@1"] and not m.skipPairs["Dee@1"], "then their listings: counted, no longer skipped")
-- loading again: not reset a second time
PRINTS = {}
FireEvent("ADDON_LOADED", "Marketwright")
check(m.days[math.floor((SERVER - 3000) / 86400)] ~= nil, "not reset again")
print(failures == 0 and "MW SALESV OK" or ("MW SALESV FAILS " .. failures))
