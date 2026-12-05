-- Marketwright: who sells near the lowest (from a scan's sellers), and the guild bank, read and shared
dofile(TEST_ROOT .. "/stubs.lua")
local after0 = C_Timer.After
C_Timer.After = function(d, fn) return after0(d > 0 and d or 1 / 60, fn) end
local failures = 0
local function check(cond, msg) if not cond then failures = failures + 1 print("FAIL: " .. msg) end end
REPL = {}
C_AuctionHouse = C_AuctionHouse or {}
C_AuctionHouse.ReplicateItems = function() C_Timer.After(1, function() FireEvent("REPLICATE_ITEM_LIST_UPDATE") end) end
C_AuctionHouse.GetNumReplicateItems = function() return #REPL end
C_AuctionHouse.GetReplicateItemInfo = function(i)
  local r = REPL[i + 1]
  if not r then return nil end
  return "name", 1, r[2], 1, true, 1, 1, 0, 0, r[3], 0, false, nil, r[5], r[5], 0, r[1], true
end
C_AuctionHouse.GetReplicateItemTimeLeft = function(i) return REPL[i + 1][4] end
C_ChatInfo = C_ChatInfo or {}
C_ChatInfo.RegisterAddonMessagePrefix = C_ChatInfo.RegisterAddonMessagePrefix or function() return true end
C_ChatInfo.SendAddonMessage = function() return 0 end
-- the guild bank: two tabs you can see
GB = { [1] = { [1] = { 2589, 20 }, [2] = { 2589, 15 } }, [2] = { [5] = { 2840, 40 } } }
function GetGuildInfo() return "It Was Us" end
function GetNumGuildBankTabs() return 2 end
function GetGuildBankTabInfo(tab) return "Tab " .. tab, 1, true end
function GetCurrentGuildBankTab() return 1 end
LOADED = { [1] = true }
function QueryGuildBankTab(tab) LOADED[tab] = true C_Timer.After(0.2, function() FireEvent("GUILDBANKBAGSLOTS_CHANGED") end) end
function GetGuildBankItemLink(tab, slot) local e = LOADED[tab] and GB[tab][slot] return e and ("|Hitem:" .. e[1] .. "::|h") or nil end
function GetGuildBankItemInfo(tab, slot) local e = LOADED[tab] and GB[tab][slot] return 1, e and e[2] or 0 end
for _, f in ipairs({ "Marketwright.lua", "Kit.lua", "AH.lua", "Inventory.lua", "Sync.lua", "Recipes.lua", "Crafters.lua", "History.lua", "Settings.lua" }) do
  assert(loadfile(MW_ROOT .. "/" .. f))("Marketwright", {})
end
local MW = Marketwright
FireEvent("ADDON_LOADED", "Marketwright")
FireEvent("PLAYER_LOGIN")
Advance(0.1)
-- linen: Ann and Bob at the lowest (20c each), Cid well above; you (Jesus Macy) at the lowest too
REPL = {
  { 2589, 20, 400, 4, "Ann" }, { 2589, 10, 205, 4, "Bob" }, { 2589, 5, 150, 4, "Cid" },
  { 2589, 20, 400, 4, "Jesus Macy" }, { 9999, 1, 50000, 4, "Ann" },
}
FireEvent("AUCTION_HOUSE_SHOW") Advance(5)
local low, listed, _, _, near = MW.Item(2589)
check(low == 20 and near == 2, "linen: 2 others near the lowest, you and Cid not counted (got " .. tostring(near) .. ")")
local _, _, _, _, near2 = MW.Item(9999)
check(near2 == 1, "one seller of the breastplate")
FireEvent("AUCTION_HOUSE_CLOSED")
-- the guild bank: both tabs read
FireEvent("GUILDBANKFRAME_OPENED") Advance(2)
FireEvent("GUILDBANKFRAME_CLOSED") Advance(0.1)
local gb = MW.Inventory.GuildBank()
check(gb[2589] == 35 and gb[2840] == 40, "guild bank: 35 linen, 40 bars (got " .. tostring(gb[2589]) .. ", " .. tostring(gb[2840]) .. ")")
-- what's shared, read by a guildmate whose copy is older
local text = MW.Inventory.GBText()
local DB = MW.I.DB()
local key = MW.MarketKey() .. "|It Was Us"
DB.gbank[key] = { tabs = { [1] = { at = 1, items = { [2589] = 1 } } } }
MW.Inventory.GBGot("Bob-Forever", text)
gb = MW.Inventory.GuildBank()
check(gb[2589] == 35 and gb[2840] == 40, "a guildmate gets the newer tabs")
-- older news doesn't replace newer
MW.Inventory.GBGot("Eve-Forever", key .. "\n1,5,2589:999")
check(MW.Inventory.GuildBank()[2589] == 35, "an older tab doesn't replace a newer one")
print(failures == 0 and "MW SHARE OK" or ("MW SHARE FAILS " .. failures))
