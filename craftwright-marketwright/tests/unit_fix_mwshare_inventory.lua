-- Inventory.lua, three faults found in review, 11 Dec 2026:
--   1. the guild bank: a tab the server hadn't answered for yet was kept as empty, and sent to the whole guild, when
--      the bank was shut early (the event that says "a tab came" doesn't say which, and was put down to the last asked)
--   2. the mailbox with more mail than it shows: sales alike (same item, price, how many) that came into view after
--      the first lot was taken weren't counted
--   3. a vendor sale noted before the game knew the item's name kept "Item 4242" for good
dofile(TEST_ROOT .. "/stubs.lua")
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
C_EncodingUtil = { CompressString = function(s) return s end, EncodeBase64 = function(s) return s end, DecodeBase64 = function(s) return s end, DecompressString = function(s) return s end }
local sentG = {}
C_ChatInfo = C_ChatInfo or {}
C_ChatInfo.RegisterAddonMessagePrefix = function() return true end
C_ChatInfo.SendAddonMessage = function(prefix, text) sentG[#sentG + 1] = text return 0 end
function IsInGuild() return true end
-- the guild bank: three tabs; the server takes LAG seconds to answer for one, and the answer doesn't say which
GB = { [1] = { [1] = { 2589, 20 } }, [2] = { [5] = { 2840, 40 } }, [3] = { [7] = { 2318, 10 } } }
LOADED, LAG, ASKS = {}, 0.5, {}
function GetGuildInfo() return "It Was Us" end
function GetNumGuildBankTabs() return 3 end
function GetGuildBankTabInfo(tab) return "Tab " .. tab, 1, true end
function GetCurrentGuildBankTab() return 1 end
local visit = 0
function QueryGuildBankTab(tab)
  local v = visit
  ASKS[#ASKS + 1] = tab
  C_Timer.After(LAG, function() if v == visit then LOADED[tab] = true FireEvent("GUILDBANKBAGSLOTS_CHANGED") end end)
end
function GetGuildBankItemLink(tab, slot) local e = LOADED[tab] and GB[tab][slot] return e and ("|Hitem:" .. e[1] .. "::|h") or nil end
function GetGuildBankItemInfo(tab, slot) local e = LOADED[tab] and GB[tab][slot] return 1, e and e[2] or 0 end
-- the mailbox: MAILBOX is every mail, the first SHOWN of them are in view
MAILBOX, SHOWN = {}, 0
function GetInboxNumItems() return SHOWN, #MAILBOX end
function GetInboxInvoiceInfo(i) local m = MAILBOX[i] return m.kind or "seller", m.name, nil, m.bid, m.bid, 0, m.cut or 0, 0, 0, 0, m.n end
function GetInboxHeaderInfo(i) local m = MAILBOX[i] return nil, nil, "Auction House", "x", m.bid - (m.cut or 0), 0, 30 end
function GetInboxItem() return nil end
NAMES = { ["Copper Bar"] = 2840, ["Linen Cloth"] = 2589 }
C_Item = C_Item or {}
C_Item.GetItemInfoInstant = function(name) return NAMES[name] end
local KNOWN_NAMES = {}
C_Item.GetItemNameByID = function(id) return KNOWN_NAMES[id] end
for _, f in ipairs({ "Marketwright.lua", "Kit.lua", "AH.lua", "Inventory.lua", "Sync.lua", "Recipes.lua", "Crafters.lua", "History.lua", "Charts.lua", "Settings.lua" }) do
  assert(loadfile(MW_ROOT .. "/" .. f))("Marketwright", {})
end
local MW = Marketwright
FireEvent("ADDON_LOADED", "Marketwright")
FireEvent("PLAYER_LOGIN")
Advance(60)
local Inv = MW.Inventory

---------------------------------------------------------------------------------------------------------------------
-- 1. the guild bank
local function open() visit = visit + 1 LOADED = { [1] = true } ASKS = {} FireEvent("GUILDBANKFRAME_OPENED") end
local function shut() FireEvent("GUILDBANKFRAME_CLOSED") Advance(0.1) end
local function sentEmpty(tab)
  local text = Inv.GBText()
  for line in text:gmatch("[^\n]+") do if line:match("^" .. tab .. ",%d+,$") then return true end end
  return false
end
open() Advance(20) shut()
local gb = Inv.GuildBank()
check(gb[2589] == 20 and gb[2840] == 40 and gb[2318] == 10, "a long visit, slow answers: every tab read")
-- shut after a second: tabs 2 and 3 haven't come
Advance(3600)
open() Advance(1.0) shut()
gb = Inv.GuildBank()
check(gb[2840] == 40, "shut before tab 2 came: its bars are still counted (got " .. tostring(gb[2840]) .. ")")
check(gb[2318] == 10, "and tab 3's leather (got " .. tostring(gb[2318]) .. ")")
check(not sentEmpty(2) and not sentEmpty(3), "no tab goes to the guild as empty")
-- the tab on screen, not sent yet by the server, and shut at once
Advance(3600)
visit = visit + 1 LOADED = {} ASKS = {} FireEvent("GUILDBANKFRAME_OPENED")
Advance(0.6) shut()
check(Inv.GuildBank()[2589] == 20, "shut before the tab on screen came: its cloth is still counted (got " .. tostring(Inv.GuildBank()[2589]) .. ")")
check(not sentEmpty(1), "and it doesn't go to the guild as empty")
-- an event that is no answer (a guildmate moving something) while a tab is asked for, then shut before its answer
Advance(3600)
open() Advance(1.0)                      -- tab 1 has answered; tab 2 is asked for, and its answer is 0.4 seconds off
check(ASKS[#ASKS] == 2, "tab 2 is the one asked for (got " .. tostring(ASKS[#ASKS]) .. ")")
FireEvent("GUILDBANKBAGSLOTS_CHANGED")
Advance(0.05) shut()
gb = Inv.GuildBank()
check(gb[2589] == 20 and gb[2840] == 40 and gb[2318] == 10, "an event that was no answer: nothing emptied")
check(not sentEmpty(1) and not sentEmpty(2) and not sentEmpty(3), "and no tab goes to the guild as empty")
-- one asked for at a time, so an answer can be put down to its tab
Advance(3600)
open() Advance(0.75)
check(#ASKS == 1, "the next tab isn't asked for until the one before has answered (asked " .. #ASKS .. " in 0.75 seconds)")
Advance(20) shut()
-- a tab somebody really emptied is still found empty, through the same door
Advance(3600)
GB[2] = {}
open() Advance(20) shut()
gb = Inv.GuildBank()
check((gb[2840] or 0) == 0, "an emptied tab, answered for: empty (got " .. tostring(gb[2840]) .. ")")
check(gb[2589] == 20 and gb[2318] == 10, "the others as they were")
check(sentEmpty(2), "and that does go to the guild")
-- the tab on screen emptied
Advance(3600)
GB[1] = {}
open() Advance(20) shut()
check((Inv.GuildBank()[2589] or 0) == 0, "the tab on screen emptied: empty (got " .. tostring(Inv.GuildBank()[2589]) .. ")")
-- a server that never answers for a tab doesn't stop the ones after it
Advance(3600)
GB = { [1] = { [1] = { 2589, 7 } }, [2] = { [5] = { 2840, 8 } }, [3] = { [7] = { 2318, 9 } } }
local query0 = QueryGuildBankTab
QueryGuildBankTab = function(tab) if tab ~= 2 then return query0(tab) end ASKS[#ASKS + 1] = tab end
open() Advance(20) shut()
gb = Inv.GuildBank()
check(gb[2589] == 7 and gb[2318] == 9, "no answer for tab 2: tab 3 is still asked for and read (got " .. tostring(gb[2318]) .. ")")
QueryGuildBankTab = query0
-- the newer clients' door (the interaction manager) is the same
if Enum and Enum.PlayerInteractionType and Enum.PlayerInteractionType.GuildBanker then
  Advance(3600)
  visit = visit + 1 LOADED = { [1] = true } ASKS = {}
  FireEvent("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", Enum.PlayerInteractionType.GuildBanker)
  Advance(1.0)
  FireEvent("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", Enum.PlayerInteractionType.GuildBanker)
  check(Inv.GuildBank()[2318] == 9, "the same through the interaction manager")
end

---------------------------------------------------------------------------------------------------------------------
-- 2. the mailbox with more than it shows
local today = MW.I.DayOf(MW.I.Now())
local function sales(name)
  local n = 0
  for _, s in ipairs(Inv.Sales(today - 1, today)) do if s.name == name then n = n + 1 end end
  return n
end
local function update() FireEvent("MAIL_INBOX_UPDATE") end
local function take(i) table.remove(MAILBOX, i or 1) SHOWN = SHOWN - 1 update() end
MAILBOX = {}
for i = 1, 30 do MAILBOX[i] = { name = "Copper Bar", bid = 1000, cut = 50, n = 20 } end
SHOWN = 25
FireEvent("MAIL_SHOW") update()
check(sales("Copper Bar") == 25, "30 sales alike, 25 in view: 25 counted (got " .. sales("Copper Bar") .. ")")
for _ = 1, 25 do take() end
check(sales("Copper Bar") == 25, "taken: no more counted yet (got " .. sales("Copper Bar") .. ")")
SHOWN = 5 update()                      -- the other five come into view
check(sales("Copper Bar") == 30, "the 5 that came into view after are counted: 30 (got " .. sales("Copper Bar") .. ")")
FireEvent("MAIL_CLOSED")
FireEvent("MAIL_SHOW") update() FireEvent("MAIL_CLOSED")
check(sales("Copper Bar") == 30, "and not again at the next visit (got " .. sales("Copper Bar") .. ")")
-- a mailbox that empties its list and fills it again without anything being taken counts nothing twice
MAILBOX = {}
for i = 1, 30 do MAILBOX[i] = { name = "Linen Cloth", bid = 500, cut = 25, n = 20 } end
SHOWN = 25
FireEvent("MAIL_SHOW") update()
SHOWN = 0 update()
SHOWN = 25 update()
check(sales("Linen Cloth") == 25, "the list emptied and filled again, nothing taken: 25, not 50 (got " .. sales("Linen Cloth") .. ")")
-- fewer in view by more than left the server: not taken, so nothing is counted a second time
SHOWN = 10 table.remove(MAILBOX, 1) update()
SHOWN = 25 update()
check(sales("Linen Cloth") <= 25, "15 fewer in view and 1 gone from the server: nothing counted twice (got " .. sales("Linen Cloth") .. ")")
FireEvent("MAIL_CLOSED")
-- what you bought, the same way: 30 lots alike, 25 in view
MAILBOX = {}
for i = 1, 30 do MAILBOX[i] = { kind = "buyer", name = "Copper Bar", bid = 700, n = 5 } end
SHOWN = 25
FireEvent("MAIL_SHOW") update()
for _ = 1, 25 do take() end
SHOWN = 5 update()
FireEvent("MAIL_CLOSED")
local lots = 0
for _, lot in ipairs(Inv.Lots()[2840] or {}) do if lot.how == "bought" and lot.n == 5 then lots = lots + 1 end end
check(lots == 30, "30 lots bought alike, 25 in view at first: 30 noted (got " .. lots .. ")")

---------------------------------------------------------------------------------------------------------------------
-- 3. a vendor sale's name
MAILBOX, SHOWN = {}, 0
Inv.NoteVendorSale(4242, 3, 900, "Item 4242")      -- what Flips passes when nothing has the name yet
Inv.NoteVendorSale(4343, 1, 100, nil)
Inv.NoteVendorSale(4444, 1, 100, "Item 4444")      -- one the game never names
local function vendorNames()
  local out = {}
  for _, s in ipairs(Inv.Sales(today - 1, today, false, true)) do if s.vendor then out[s.id] = s.name end end
  return out
end
KNOWN_NAMES[4242], KNOWN_NAMES[4343] = "Shiny Thing", "Dull Thing"
local names = vendorNames()
check(names[4242] == "Shiny Thing", "a vendor sale noted before its name was known: named once it is (got " .. tostring(names[4242]) .. ")")
check(names[4343] == "Dull Thing", "and one noted with no name at all (got " .. tostring(names[4343]) .. ")")
check(type(names[4444]) == "string" and names[4444] ~= "", "one the game never names keeps what it had (got " .. tostring(names[4444]) .. ")")
KNOWN_NAMES[4242] = nil
check(vendorNames()[4242] == "Shiny Thing", "the name is kept, not looked up each time")
-- a name that is known when it's noted wins over a stand-in passed in
KNOWN_NAMES[4545] = "Known Thing"
Inv.NoteVendorSale(4545, 1, 100, "Item 4545")
check(vendorNames()[4545] == "Known Thing", "known at the time: saved by name (got " .. tostring(vendorNames()[4545]) .. ")")
-- an item really called something else is left alone
Inv.NoteVendorSale(4646, 1, 100, "Item of Power")
KNOWN_NAMES[4646] = "Other"
check(vendorNames()[4646] == "Item of Power", "a real name passed in is kept (got " .. tostring(vendorNames()[4646]) .. ")")
print(fails == 0 and "FIX MWSHARE INVENTORY OK" or ("FIX MWSHARE INVENTORY FAILS " .. fails))
