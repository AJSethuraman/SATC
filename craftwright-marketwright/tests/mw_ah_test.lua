-- Marketwright's auction house searches and buying, and the inventory it keeps (mail, bank)
dofile(TEST_ROOT .. "/stubs.lua")
local failures = 0
local function check(cond, msg) if not cond then failures = failures + 1 print("FAIL: " .. msg) end end

C_ChatInfo = C_ChatInfo or {}
C_ChatInfo.RegisterAddonMessagePrefix = function() return true end
C_ChatInfo.SendAddonMessage = function() return 0 end
function IsInGuild() return false end

-- the auction house: COMMODITY[id] = { rows = { {unitPrice, quantity} }, full = bool, more = { rows added on asking } }
COMMODITY, ITEMSR, CALLS = {}, {}, {}
READY = true
C_AuctionHouse = C_AuctionHouse or {}
local A = C_AuctionHouse
A.IsThrottledMessageSystemReady = function() return READY end
A.MakeItemKey = function(id) return { itemID = id, itemLevel = 0, itemSuffix = 0 } end
A.SendSearchQuery = function(key) CALLS[#CALLS + 1] = "search " .. key.itemID end
A.GetNumCommoditySearchResults = function(id) return #(COMMODITY[id] and COMMODITY[id].rows or {}) end
A.GetCommoditySearchResultInfo = function(id, i)
  local r = COMMODITY[id].rows[i]
  return { unitPrice = r[1], quantity = r[2], auctionID = 100 + i, owners = r[3], totalNumberOfOwners = r[4] }
end
A.HasFullCommoditySearchResults = function(id) return COMMODITY[id] and COMMODITY[id].full end
A.RequestMoreCommoditySearchResults = function(id)
  CALLS[#CALLS + 1] = "more " .. id
  local c = COMMODITY[id]
  for _, r in ipairs(c.more or {}) do c.rows[#c.rows + 1] = r end
  c.more, c.full = nil, true
  C_Timer.After(0.3, function() FireEvent("COMMODITY_SEARCH_RESULTS_ADDED", id) end)
  return false
end
A.GetNumItemSearchResults = function(key) return #(ITEMSR[key.itemID] or {}) end
A.GetItemSearchResultInfo = function(key, i) local r = ITEMSR[key.itemID][i] return { buyoutAmount = r[1], quantity = r[2], auctionID = 200 + i, containsOwnerItem = r[3] } end
A.HasFullItemSearchResults = function() return true end
A.StartCommoditiesPurchase = function(id, n) CALLS[#CALLS + 1] = "start " .. id .. " " .. n end
A.ConfirmCommoditiesPurchase = function(id, n) CALLS[#CALLS + 1] = "confirm " .. id .. " " .. n end
A.CancelCommoditiesPurchase = function() CALLS[#CALLS + 1] = "cancel" end
A.PlaceBid = function(aid, c) CALLS[#CALLS + 1] = "bid " .. aid .. " " .. c end

for _, f in ipairs({ "Marketwright.lua", "Kit.lua", "AH.lua", "Inventory.lua", "Sync.lua", "Recipes.lua", "Crafters.lua", "History.lua", "Settings.lua" }) do
  assert(loadfile(MW_ROOT .. "/" .. f))("Marketwright", {})
end
local MW = Marketwright
FireEvent("ADDON_LOADED", "Marketwright")
MarketwrightDB.autoScan = false
FireEvent("PLAYER_LOGIN")
Advance(0.1)

local got = {}
MW.AH.OnResults(function(kind, id, ls, full) got[#got + 1] = { kind = kind, id = id, ls = ls, full = full } end)
local boughtIds = {}
MW.AH.OnBought(function(aid) boughtIds[#boughtIds + 1] = aid end)

FireEvent("AUCTION_HOUSE_SHOW")
check(MW.AH.Ready(), "ready at the auction house")

-- a commodity, whole in one answer
COMMODITY[2589] = { rows = { { 30, 100 }, { 28, 40 } }, full = true }
MW.AH.Search(2589)
FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 2589)
check(#got == 1 and got[1].kind == "commodity" and got[1].full and #got[1].ls == 2, "commodity answer delivered")
local low, listed = MW.Item(2589)
-- who sells at each price: the names joined, and the game's own count of them where it gives one
COMMODITY[2590] = { rows = { { 30, 100, { "Ann", "Bob" }, 5 }, { 28, 40, { "Cid" } }, { 31, 7, {} } }, full = true }
MW.AH.Search(2590)
FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 2590)
do
  local ls = got[#got].ls
  check(ls[1].owners == "Ann/Bob" and ls[1].sellers == 5, "a price's sellers: the names, and the game's count of 5")
  check(ls[2].owners == "Cid" and ls[2].sellers == nil, "no count from the game: none kept")
  check(ls[3].owners == nil and ls[3].sellers == nil, "no names: none")
end
got[#got] = nil
check(low == 28 and listed == 140, "its prices noted (got " .. tostring(low) .. ", " .. tostring(listed) .. ")")

-- a busy commodity: first batch, then asks for more, then the whole of it
COMMODITY[4306] = { rows = { { 200, 20 } }, full = false, more = { { 210, 30 }, { 220, 50 } } }
MW.AH.Search(4306)
FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 4306)
Advance(0.5)
check(CALLS[#CALLS] == "more 4306" or CALLS[#CALLS - 0] == "more 4306", "asked for the rest")
local last = got[#got]
check(last.id == 4306 and last.full and #last.ls == 3, "the whole order book delivered (got " .. tostring(#last.ls) .. ")")

-- throttled: waits for the server, then asks
COMMODITY[2592] = { rows = { { 50, 10 } }, full = false, more = { { 60, 10 } } }
READY = false
local n0 = #got
MW.AH.Search(2592)
FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 2592)
check(#got == n0, "waiting for the throttle")
READY = true
FireEvent("AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
Advance(0.5)
check(got[#got].id == 2592 and got[#got].full, "asked once the server allowed it")

-- an item that doesn't stack: "57 at 2s" is 57 auctions at 2s each
ITEMS[7089] = { name = "Pattern", icon = 1, stack = 1, sell = 100 }
ITEMSR[7089] = { { 20000, 57 }, { 15000, 1, true } }
MW.AH.Search(7089)
FireEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 7089 })
local it = got[#got]
check(it.kind == "item" and it.ls[1].price == 15000 and it.ls[1].own, "cheapest first, yours marked")
check(it.ls[2].price == 20000 and it.ls[2].qty == 57, "57 at 2g each (got " .. tostring(it.ls[2].price) .. ")")

-- none listed: noted as none
ITEMSR[7090] = {}
MW.AH.Search(7090)
FireEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 7090 })
local l2, q2 = MW.Item(7090)
check(l2 == nil and q2 == 0, "none listed, noted")

-- no answer at all: after a while, an empty partial one (not noted as none listed)
local n1 = #got
MW.AH.Search(7091)
Advance(10)
check(#got == n1 + 1 and not got[#got].full and #got[#got].ls == 0, "timed out: told, as partial")
check(MW.Item(7091) == nil or select(4, MW.Item(7091)) == nil or select(2, MW.Item(7091)) == 0, "")

-- buying
MW.AH.StartCommodityPurchase(2589, 20)
MW.AH.ConfirmCommodityPurchase(2589, 20)
MW.AH.CancelCommodityPurchase()
MW.AH.BuyAuction(201, 15000.4)
check(table.concat(CALLS, "|"):find("start 2589 20|confirm 2589 20|cancel|bid 201 15000", 1, true), "purchases sent (got " .. table.concat(CALLS, "|") .. ")")
FireEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 201)
check(boughtIds[1] == 201, "bought announced")
FireEvent("AUCTION_HOUSE_CLOSED")

-- inventory: the bank when you're at it, the mailbox when you open it
BANKSIZE = 28
for b = 0, 4 do BAGS[b] = BAGS[b] or {} end
BAGS[-1] = { { itemID = 2589, stackCount = 20 }, { itemID = 2589, stackCount = 15 } }
FireEvent("BANKFRAME_OPENED") Advance(0.5)
FireEvent("BANKFRAME_CLOSED")
BAGS[-1] = {}   -- the game no longer reports the bank once you've left (this stub)
local bags, bank, mail = MW.Inventory.Has(2589)
check(bank == 35, "bank remembered: 35 (got " .. tostring(bank) .. ")")
INBOX = { { sender = "AH", items = { { 4306, 20 }, { 4306, 5 } } } }
FireEvent("MAIL_SHOW")
FireEvent("MAIL_INBOX_UPDATE")
FireEvent("MAIL_CLOSED")
local _, _, m2 = MW.Inventory.Has(4306)
check(m2 == 25, "mailbox remembered: 25 (got " .. tostring(m2) .. ")")
check(MW.Inventory.MailAt() == SERVER, "when it was read")

-- posting: a commodity in copper, an item in whole silver, the deposit, your auctions
ITEMS[2589] = ITEMS[2589] or { name = "Linen Cloth", stack = 20, sell = 1 }
ITEMS[2580] = { name = "Linen Shirt", stack = 1, sell = 20 }
ItemLocation = { CreateFromBagAndSlot = function(_, b, s) return { bag = b, slot = s } end }
POSTS, OWNED, CONFIRM = {}, {}, false
A.SupportsCopperValues = function() return true end
A.GetItemKeyInfo = function(key) return { isCommodity = key.itemID == 2589 } end
A.GetItemCommodityStatus = function(loc) local e = BAGS[loc.bag][loc.slot] return e.itemID == 2589 and 2 or 1 end
A.IsSellItemValid = function() return true end
A.PostCommodity = function(loc, d, n, unit) POSTS[#POSTS + 1] = { "commodity", BAGS[loc.bag][loc.slot].itemID, d, n, unit } return CONFIRM end
A.ConfirmPostCommodity = function(loc, d, n, unit) POSTS[#POSTS + 1] = { "confirm", BAGS[loc.bag][loc.slot].itemID, d, n, unit } return true end
A.PostItem = function(loc, d, n, bid, buyout) POSTS[#POSTS + 1] = { "item", BAGS[loc.bag][loc.slot].itemID, d, n, buyout } return false end
A.CalculateCommodityDeposit = function(id, d, n) return 15 * n end
A.CalculateItemDeposit = function(loc, d, n) return 300 * n end
A.QueryOwnedAuctions = function() CALLS[#CALLS + 1] = "owned" C_Timer.After(0.3, function() FireEvent("OWNED_AUCTIONS_UPDATED") end) end
A.GetOwnedAuctions = function() return OWNED end
for b = 0, 4 do BAGS[b] = {} end
BAGS[0][1] = { itemID = 2589, stackCount = 20 }
BAGS[0][2] = { itemID = 2580, stackCount = 1 }
BAGS[0][3] = { itemID = 2580, stackCount = 1 }
OWNED = { { itemKey = { itemID = 2589 }, quantity = 5, status = 0, timeLeftSeconds = 3600 },
          { itemKey = { itemID = 2589 }, quantity = 3, status = 1, timeLeftSeconds = 0 } }
FireEvent("AUCTION_HOUSE_SHOW") Advance(3)
check(MW.AH.Listed(2589) == 5, "your auctions read: 5 up, the sold 3 not counted (got " .. MW.AH.Listed(2589) .. ")")
local postedN
MW.AH.OnPosted(function(id, n) postedN = (postedN or 0) + n end)
local ok, unit = MW.AH.Post(2589, 6, 457.6)
check(ok == true and POSTS[1][1] == "commodity" and POSTS[1][4] == 6 and POSTS[1][5] == 457 and POSTS[1][3] == 2,
  "commodity: 6 at 457c for 24 hours (got " .. tostring(POSTS[1] and POSTS[1][5]) .. ")")
check(MW.AH.Deposit(2589, 6) == 90, "deposit from the client")
FireEvent("AUCTION_HOUSE_AUCTION_CREATED", 9001)
check(postedN == 6, "told when it's up")
check(MW.AH.Listed(2589) == 11, "counted as up right away: 11")
Advance(2)
check(CALLS[#CALLS] == "owned", "your auctions read again after posting")
ok = MW.AH.Post(2580, 2, 12345)
check(ok == true and POSTS[2][1] == "item" and POSTS[2][5] == 12300 and POSTS[2][4] == 2, "item that doesn't stack: 2 auctions at 1g 23s each, whole silver (got " .. tostring(POSTS[2][5]) .. ")")
FireEvent("AUCTION_HOUSE_AUCTION_CREATED", 9002)
-- far under the usual: the game asks again
CONFIRM = true
ok = MW.AH.Post(2589, 1, 5)
check(ok == "confirm", "the game wants a second press")
check(MW.AH.ConfirmPost() == true and POSTS[#POSTS][1] == "confirm", "second press sends it")
-- copper not taken: whole silver for commodities too
A.SupportsCopperValues = function() return false end
check(MW.AH.PostPrice(2589, 457) == 400, "no copper: whole silver (got " .. MW.AH.PostPrice(2589, 457) .. ")")
check(MW.AH.PostPrice(2589, 37) == 100, "never under 1s then")
-- a search that times out says what came, so a search never answered is told from one answered in part
local function logged(what)
  for _, l in ipairs(MarketwrightDB.log or {}) do if l:find(what, 1, true) then return l end end
end
READY = false
MW.AH.Search(5000)
READY = true
Advance(10)
check(logged("search 5000: no full answer in 8 s (0 answers, 0 listings, 0 more asked, sent while the house was busy)"),
  "nothing came, and it went while the house was busy")
local more0 = A.RequestMoreCommoditySearchResults
A.RequestMoreCommoditySearchResults = function(id) CALLS[#CALLS + 1] = "more " .. id return false end   -- never answered
COMMODITY[5001] = { rows = { { 10, 5 }, { 12, 5 } }, full = false }
MW.AH.Search(5001)
FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", 5001)
Advance(10)
A.RequestMoreCommoditySearchResults = more0
check(logged("search 5001: no full answer in 8 s (1 answers, 2 listings, 1 more asked)"),
  "the first part came, the rest never did (got " .. tostring(MarketwrightDB.log[#MarketwrightDB.log]) .. ")")

-- closed: refused
FireEvent("AUCTION_HOUSE_CLOSED")
local no, why = MW.AH.Post(2589, 1, 500)
check(no == false and why:find("closed"), "closed: not posted")

for _, p in ipairs(PRINTS) do if p:find("error") then failures = failures + 1 print("PRINT: " .. p) end end
for _, l in ipairs(MarketwrightDB.log or {}) do if l:find("error") then failures = failures + 1 print("LOG: " .. l) end end
print(failures == 0 and "MW AH OK" or (failures .. " MW AH FAILURES"))
