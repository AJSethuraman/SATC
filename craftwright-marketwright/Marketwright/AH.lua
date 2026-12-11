-- Marketwright's auction house: searching one item and buying, for Craftwright and anything else.
--
--   Marketwright.AH.Ready()                    a search or purchase can go out now
--   Marketwright.AH.Search(itemID)             every listing of an item; the answer comes to OnResults
--   Marketwright.AH.OnResults(fn)              fn(kind ("commodity" or "item"), itemID, listings, full)
--                                              listings: { price (each), qty, buyout (an item auction's), auctionID, own },
--                                              cheapest first; full false when the server only sent part of a busy one
--   Marketwright.AH.StartCommodityPurchase(itemID, n) / ConfirmCommodityPurchase(itemID, n) / CancelCommodityPurchase()
--   Marketwright.AH.BuyAuction(auctionID, buyout)
--   Marketwright.AH.OnBought(fn)               fn(auctionID) when an item auction is bought
--   Marketwright.AH.Busy()                     a search of ours is waiting for its answer
--   Marketwright.AH.UserQuiet()                seconds before background searches may go again after you searched or
--                                              browsed yourself in the auction house window, or another add-on
--                                              searched (nil: they may now)
--   Marketwright.AH.OtherQuiet()               the seconds of that for another add-on's searching, and its name
-- A stack bought here (a commodity, by anyone: you in the auction house window, Craftwright) comes straight to your
-- bags and sends no mail to say what it cost, so it's noted as it goes through (Marketwright.Inventory.NoteBuy): the
-- game is asked for a price for n (StartCommoditiesPurchase), says the total (COMMODITY_PRICE_UPDATED), and says when
-- it's bought (COMMODITY_PURCHASE_SUCCEEDED).
-- Every full answer also goes into Marketwright's prices (MW.NoteSearch).
--
-- A sweep: the auction house's own list of everything (one browse, then a page at a time), each thing's lowest price
-- and how many are up, many hundreds an answer where a search is one item. Into Marketwright's prices (MW.NoteBrowse)
-- and to anyone listening there (MW.OnLook). It shares the list with the auction house window, so it waits while
-- you're browsing there yourself (AH.SWEEP_QUIET after your last browse).
--   Marketwright.AH.Sweep()                    starts one: true, or false and why ("busy", "browsing", "closed")
--   Marketwright.AH.Sweeping()                 one is under way: when it started, pages so far, and whether a page is out
--   Marketwright.AH.LastSweep()                when the last one finished, how long it took, things seen, pages, and
--                                              whether it reached the end of the list
--   Marketwright.AH.OnSwept(fn)                fn(seconds, things seen, whole) when one finishes; whole false when it
--                                              ended short of the list's end (a page never came)
--
-- Selling, from your bags. The game wants a key or mouse press behind every post, so each is one click.
--   Marketwright.AH.PostPrice(itemID, price)   the price as the auction house takes it (see Step)
--   Marketwright.AH.Post(itemID, n, unit)      posts n at unit each for 24 hours: true; "confirm" (the game asks
--                                              again: the price is far under the usual); or false and why
--   Marketwright.AH.ConfirmPost()              the second press, for "confirm"
--   Marketwright.AH.Deposit(itemID, n, unit)   what posting that costs up front (nil with the auction house closed)
--   Marketwright.AH.DepositEach(itemID)        one's deposit for 24 hours, kept from the last time the house was open
--   Marketwright.AH.OnPosted(fn)               fn(itemID, n) once it's up; Marketwright.AH.OnError(fn) fn(text)
--   Marketwright.AH.Listed(itemID)             how many you have up, and when that was seen (your auctions, read
--                                              each time the auction house opens and after each post)

local MW = Marketwright
local I = MW.I
local AH = {}
MW.AH = AH

local SORTS = { { sortOrder = 0, reverseSort = false } }   -- by price
local MAX_MORE = 10      -- batches asked for past the first, for a busy item
local TIMEOUT = 8        -- seconds since a search was sent or its last batch came: answer with what came
local TIMEOUT_ALL = 12   -- seconds a search may take in all, however its batches keep coming (owner, 11 Dec 2026)

-- An item's name, for the log (its number only when no name can be found). Asked for when the line is written:
-- Flips.lua loads after this file.
local function Name(id)
  local F = MW.Flips
  if F and F.ItemName then return F.ItemName(id) end
  local name = C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(id)
  return name or tostring(id)
end

local results, bought = {}, {}
local cur   -- the search in flight: { id, key, kind, count, more, waiting, at (sent, or its last batch), sent }
local late = {}  -- [item] = true: a search of it ran out of time, and what's left of its answer isn't delivered again
                 -- (until it's searched again or its whole answer comes; another item's search doesn't forget it)
local buying   -- a stack being bought: { id, n, total (nil until the game says it) }

function AH.OnResults(fn) results[#results + 1] = fn end
function AH.OnBought(fn) bought[#bought + 1] = fn end

function AH.Ready()
  return MW.S.ahOpen and C_AuctionHouse and C_AuctionHouse.IsThrottledMessageSystemReady
    and C_AuctionHouse.IsThrottledMessageSystemReady() or false
end

-- Who's selling, for the record kept for the Forge (MW.Record): the names joined by "/" ("player" is you). The game
-- names 4 a price at most, and not always with the first answer: of the Forge's 54,339 search listings to 8 Dec 2026,
-- 9 in 10 of the cheapest came named and 1 in 4 of the fourth cheapest, and 384 of 2,268 searches that found the same
-- listings twice had more names the second time.
local function Owners(r)
  if type(r.owners) ~= "table" or #r.owners == 0 then return nil end
  return table.concat(r.owners, "/")
end

local function Commodity(itemID)
  local out = {}
  for i = 1, C_AuctionHouse.GetNumCommoditySearchResults(itemID) or 0 do
    local r = C_AuctionHouse.GetCommoditySearchResultInfo(itemID, i)
    if r and (r.unitPrice or 0) > 0 then
      out[#out + 1] = { price = r.unitPrice, qty = r.quantity or 1, auctionID = r.auctionID, own = r.containsOwnerItem,
                        owners = Owners(r), sellers = tonumber(r.totalNumberOfOwners), left = r.timeLeftSeconds }
    end
  end
  return out
end

-- An item that doesn't stack listed as "57 at 2s" is 57 auctions at 2s each, bought one at a time.
local function Items(key)
  local out = {}
  local single = C_Item and C_Item.GetItemMaxStackSizeByID and C_Item.GetItemMaxStackSizeByID(key.itemID) == 1
  for i = 1, C_AuctionHouse.GetNumItemSearchResults(key) or 0 do
    local r = C_AuctionHouse.GetItemSearchResultInfo(key, i)
    if r and (r.buyoutAmount or 0) == 0 then
      out.bidOnly = (out.bidOnly or 0) + 1   -- a bid and no buyout: can't be bought outright (for the log)
    elseif r then
      local qty = (r.quantity or 0) > 0 and r.quantity or 1
      local each = single and qty > 1
      out[#out + 1] = { price = each and r.buyoutAmount or r.buyoutAmount / qty, qty = qty, buyout = r.buyoutAmount,
                        each = each or nil, auctionID = r.auctionID, own = r.containsOwnerItem, owners = Owners(r), left = r.timeLeft }
    end
  end
  table.sort(out, function(a, b) return a.price < b.price end)
  return out
end

local function Deliver(kind, itemID, listings, full)
  if cur and cur.id == itemID then cur = nil end
  if full then MW.NoteSearch(itemID, listings) end
  for _, fn in ipairs(results) do
    local ok, err = pcall(fn, kind, itemID, listings, full)
    if not ok then I.Log("search answer error: %s", tostring(err)) end
  end
end

local ours = false   -- a search query (or an ask for more of one) going out is one of ours, not the auction house window's
local userSearch     -- when you last searched an item yourself in the auction house window (GetTime())
local sweep          -- a sweep under way (see AH.Sweep)
local userBrowse     -- when you last browsed yourself: pressed Search, or loaded more of the list by scrolling it
local sending = false   -- a browse query, or an ask for the list's next page, going out is a sweep's

-- Another add-on searching the house (Auctionator's searches, say): sweeps and background searches wait for it as
-- they do for you (AH.OtherQuiet), so the two don't share the house's turns and slow it. The owner, 10 Dec 2026: "i
-- need MW to not scan when there is any item search going on outside of itself - for at least active time rules",
-- "i suspect that MW is why their "AH is lagging"", and of a wait past that: "why disable it altogether???".
-- Whose it is: the first add-on folder in the call's stack that isn't the game's own (Blizzard_, the auction house
-- window: that's you), Marketwright or Craftwright. nil without one, or without debugstack: taken to be you.
local otherAt, otherWho
local function Caller()
  if type(debugstack) ~= "function" then return nil end
  local ok, st = pcall(debugstack, 2, 30, 0)
  if not (ok and type(st) == "string") then return nil end
  for name in st:gmatch("[Aa][Dd][Dd][Oo][Nn][Ss][/\\]([^/\\\"'%]:]+)[/\\]") do
    if not (name:find("^Blizzard_") or name:find("^Marketwright") or name:find("^Craftwright")) then return name end
  end
  return nil
end
-- a query that isn't ours went out: true when it's another add-on's (noted, and a sweep under way stops)
local function Other()
  local who = Caller()
  if not who then return false end
  otherAt, otherWho = GetTime(), who
  if sweep and AH.SweepEnd then AH.SweepEnd(false) end
  return true
end

function AH.Search(itemID)
  if not (MW.S.ahOpen and C_AuctionHouse and C_AuctionHouse.SendSearchQuery) then return false end
  -- gear: the version the auction house's list last showed cheapest (a plain item number finds none "of the Monkey")
  local key = MW.S.keys and MW.S.keys[itemID] or C_AuctionHouse.MakeItemKey(itemID)
  -- ready: whether the house said it could take one when this went (one sent when it couldn't may never be answered)
  cur = { id = itemID, key = key, count = 0, more = 0, at = GetTime(), sent = GetTime(), events = 0, ready = AH.Ready() }
  late[itemID] = nil
  ours = true
  local ok, err = pcall(C_AuctionHouse.SendSearchQuery, key, SORTS, true)
  ours = false
  if not ok then error(err, 0) end
  return true
end

function AH.Busy() return cur ~= nil end

-- a search that isn't ours: you, opening an item in the auction house window
if hooksecurefunc and C_AuctionHouse and C_AuctionHouse.SendSearchQuery then
  pcall(hooksecurefunc, C_AuctionHouse, "SendSearchQuery", function(key)
    if type(key) == "table" and key.itemID then late[key.itemID] = nil end
    if not ours and not Other() then userSearch = GetTime() end
  end)
end
-- The other asks: more of a search or of the list, or a full scan. Another add-on's: noted as its searching. Yours
-- (the auction house window asks for more as you scroll a long list): your searching or browsing, as pressing Search
-- is. Before 11 Dec 2026 only another add-on's counted, so a sweep could replace the list you were scrolling.
local function Hook(fn, mine)
  if hooksecurefunc and C_AuctionHouse and C_AuctionHouse[fn] then
    pcall(hooksecurefunc, C_AuctionHouse, fn, function() if not Other() and mine then mine() end end)
  end
end
local function MoreSearch() if not ours then userSearch = GetTime() end end
Hook("RequestMoreCommoditySearchResults", MoreSearch)
Hook("RequestMoreItemSearchResults", MoreSearch)
-- not while a sweep is under way: the list on screen is the sweep's then, and the window may ask for more of it itself
Hook("RequestMoreBrowseResults", function() if not sending and not sweep then userBrowse = GetTime() end end)
Hook("ReplicateItems")

local function AskMore()
  if not cur then return end
  if not AH.Ready() then cur.waiting = true return end
  cur.waiting = false
  cur.more = cur.more + 1
  local ok, full
  ours = true
  if cur.kind == "commodity" then ok, full = pcall(C_AuctionHouse.RequestMoreCommoditySearchResults, cur.id)
  else ok, full = pcall(C_AuctionHouse.RequestMoreItemSearchResults, cur.key) end
  ours = false
  if not ok then error(full, 0) end
  if full then
    if cur.kind == "commodity" then Deliver("commodity", cur.id, Commodity(cur.id), true)
    else Deliver("item", cur.id, Items(cur.key), true) end
  end
end

-- An answer, or more of one: whole, deliver; a first batch of a busy item, ask for the rest (up to MAX_MORE more).
local function Answer(kind, itemID, key, added)
  local ls = kind == "commodity" and Commodity(itemID) or Items(key)
  local full
  if kind == "commodity" then full = C_AuctionHouse.HasFullCommoditySearchResults(itemID)
  else full = C_AuctionHouse.HasFullItemSearchResults(key) end
  if full then
    late[itemID] = nil
    return Deliver(kind, itemID, ls, true)
  end
  -- more of a search that ran out of time and was answered with what had come: not answered a second time
  if late[itemID] and not (cur and cur.id == itemID) then return end
  if cur and cur.id == itemID then cur.events = (cur.events or 0) + 1 end
  if not added and #ls == 0 then return end   -- the first batch is still on its way
  if cur and cur.id == itemID then
    cur.kind = kind
    if #ls > cur.count and cur.more < MAX_MORE then
      cur.count = #ls
      cur.at = GetTime()   -- still coming: the wait is from this batch (only one that added listings)
      AskMore()
      return
    end
  end
  Deliver(kind, itemID, ls, false)
end

local ev = CreateFrame("Frame")
local handlers = {
  COMMODITY_SEARCH_RESULTS_UPDATED = function(itemID) Answer("commodity", itemID, nil, false) end,
  COMMODITY_SEARCH_RESULTS_ADDED = function(itemID) Answer("commodity", itemID, nil, true) end,
  ITEM_SEARCH_RESULTS_UPDATED = function(key) if key then Answer("item", key.itemID, key, false) end end,
  ITEM_SEARCH_RESULTS_ADDED = function(key) if key then Answer("item", key.itemID, key, true) end end,
  AUCTION_HOUSE_THROTTLED_SYSTEM_READY = function() if cur and cur.waiting then AskMore() end AH.SweepMore() end,
  COMMODITY_PRICE_UPDATED = function(_, total) if buying then buying.total = total end end,
  COMMODITY_PURCHASE_SUCCEEDED = function()
    local b = buying
    buying = nil
    if not (b and b.total and (b.n or 0) > 0) then I.Log("bought a stack: no price seen for it, no cost kept") return end
    I.Log("bought %d x %s for %s", b.n, Name(b.id), MW.Money(b.total))
    if MW.Inventory and MW.Inventory.NoteBuy then MW.Inventory.NoteBuy(b.id, b.n, b.total) end
  end,
  COMMODITY_PURCHASE_FAILED = function() buying = nil end,
  AUCTION_HOUSE_PURCHASE_COMPLETED = function(auctionID)
    for _, fn in ipairs(bought) do pcall(fn, auctionID) end
  end,
  AUCTION_HOUSE_CLOSED = function() cur = nil AH.SweepEnd(false) end,
  -- the auction house's own list (a name typed, a category opened, a sweep): the lowest and how many are up of each
  -- thing in it. Added to it: just what was added, when the game says.
  AUCTION_HOUSE_BROWSE_RESULTS_UPDATED = function()
    if C_AuctionHouse.GetBrowseResults then MW.NoteBrowse(C_AuctionHouse.GetBrowseResults()) end
    AH.SweepPage()
  end,
  AUCTION_HOUSE_BROWSE_RESULTS_ADDED = function(added)
    local list = type(added) == "table" and added or (C_AuctionHouse.GetBrowseResults and C_AuctionHouse.GetBrowseResults())
    if list then MW.NoteBrowse(list, type(added) == "table") end
    AH.SweepPage()
  end,
}
for e in pairs(handlers) do ev:RegisterEvent(e) end
ev:SetScript("OnEvent", function(_, e, ...)
  local ok, err = pcall(handlers[e], ...)
  if not ok then I.Log("%s error: %s", e, tostring(err)) if MW.Caught then MW.Caught(err, e) end end
end)

-- A search that's gone quiet: answer with what came. Quiet is TIMEOUT since it was sent or since its last batch that
-- added listings (before 11 Dec 2026 it was since it was sent, so a busy item whose batches were still arriving was
-- cut off at 8 s, and the next batch was delivered as a second answer); and TIMEOUT_ALL in all, so one search can't
-- hold the others for long.
C_Timer.NewTicker(1, function()
  local quiet = cur and GetTime() - cur.at > TIMEOUT
  if quiet or (cur and GetTime() - (cur.sent or cur.at) > TIMEOUT_ALL) then
    local c = cur
    cur, late[c.id] = nil, true
    -- what came, to tell a search never answered from one answered in part (6 Dec 2026: runs of these, each
    -- holding a flip's check for the whole 8 seconds)
    local got = c.kind == "commodity" and #Commodity(c.id) or (c.kind == "item" and #Items(c.key)) or 0
    I.Log("search %s: no full answer in %d s (%d answers, %d listings, %d more asked%s%s)", Name(c.id),
      quiet and TIMEOUT or TIMEOUT_ALL, c.events or 0, got, c.more or 0, c.waiting and ", waiting for the house" or "",
      c.ready == false and ", sent while the house was busy" or "")
    if c.kind == "commodity" then Deliver("commodity", c.id, Commodity(c.id), false)
    elseif c.kind == "item" then Deliver("item", c.id, Items(c.key), false)
    else Deliver("item", c.id, {}, false) end
  end
end)

AH.Deliver = Deliver   -- for tests

AH.SWEEP_QUIET = 120     -- seconds after you last browsed yourself before a sweep may use the list again
AH.SWEEP_YIELD = 20     -- seconds the next page waits at most for flips (MW.Flips.SweepHold)
AH.SWEEP_PAGE_WAIT = 10  -- seconds a page may take before the sweep counts as done with what came
local lastSweep
local swept = {}
function AH.OnSwept(fn) swept[#swept + 1] = fn end
function AH.Sweeping() if sweep then return sweep.at, sweep.pages, not sweep.more end end   -- 3rd: a page asked for, not in yet
function AH.LastSweep() if lastSweep then return lastSweep.at, lastSweep.took, lastSweep.seen, lastSweep.pages, lastSweep.whole end end
-- Sooner when you're plainly not using the list a sweep would replace (the owner, 8 Dec 2026: "the sweep should
-- restart when i'm obviously doing nothing, searching paused it for a whole 2 minutes"):
AH.SWEEP_AWAY = 15       -- ... seconds instead, when the list isn't on screen: you opened an item, or another tab
AH.SWEEP_STILL = 30      -- ... or this many, when the mouse hasn't moved for as long
local curX, curY, movedAt
C_Timer.NewTicker(1, function()
  if not (MW.S.ahOpen and GetCursorPosition) then return end
  local x, y = GetCursorPosition()
  if x ~= curX or y ~= curY then curX, curY, movedAt = x, y, GetTime() end
end)
local function ListAway()
  local f = rawget(_G, "AuctionHouseFrame")
  local list = type(f) == "table" and f.BrowseResultsFrame
  return type(list) == "table" and list.IsVisible ~= nil and not list:IsVisible()
end
-- seconds left of the wait after your own browse (`last`: GetTime()), or nil. item: when you last opened an item.
local function Quiet(last, item)
  local hold = AH.SWEEP_QUIET
  if ListAway() then
    hold, last = AH.SWEEP_AWAY, math.max(last, item or -math.huge)
  elseif movedAt and GetTime() - movedAt >= AH.SWEEP_STILL then
    hold = AH.SWEEP_STILL
  end
  local left = hold - (GetTime() - last)
  return left > 0 and left or nil
end

-- seconds left of the wait after another add-on's last search, and its name; nil when there's none. The same wait
-- as yours: they search while you stand at the house.
function AH.OtherQuiet()
  if not otherAt then return nil end
  local left = Quiet(otherAt)
  if left then return left, otherWho end
  return nil
end
local function Longer(a, b) if a and b then return math.max(a, b) end return a or b end

-- seconds before a sweep may use the list again after you browsed yourself or another add-on searched, or nil
function AH.BrowseQuiet()
  return Longer(userBrowse and Quiet(userBrowse, userSearch) or nil, (AH.OtherQuiet()))
end

-- the same after you browsed or searched yourself: what background searches wait for (MW.Demand)
function AH.UserQuiet()
  local last = math.max(userBrowse or -math.huge, userSearch or -math.huge)
  local mine = last ~= -math.huge and Quiet(last, userSearch) or nil
  return Longer(mine, (AH.OtherQuiet()))
end

-- a stack being bought (see the top): whoever asks the game for its price
if hooksecurefunc and C_AuctionHouse and C_AuctionHouse.StartCommoditiesPurchase then
  pcall(hooksecurefunc, C_AuctionHouse, "StartCommoditiesPurchase", function(itemID, n)
    buying = { id = itemID, n = n }
  end)
end
if hooksecurefunc and C_AuctionHouse and C_AuctionHouse.ConfirmCommoditiesPurchase then
  pcall(hooksecurefunc, C_AuctionHouse, "ConfirmCommoditiesPurchase", function(itemID, n)
    if buying and buying.id == itemID and n then buying.n = n end
  end)
end

-- a browse that isn't ours: you, in the auction house window, or another add-on
if hooksecurefunc and C_AuctionHouse and C_AuctionHouse.SendBrowseQuery then
  pcall(hooksecurefunc, C_AuctionHouse, "SendBrowseQuery", function()
    if not sending then
      if not Other() then userBrowse = GetTime() end
      if sweep then AH.SweepEnd(false) end
    end
  end)
end

function AH.Sweep()
  if not (MW.S.ahOpen and C_AuctionHouse and C_AuctionHouse.SendBrowseQuery) then return false, "closed" end
  if sweep then return false, "busy" end
  if AH.BrowseQuiet() then return false, "browsing" end
  if not AH.Ready() then return false, "busy" end
  if MW.ScanFirst and MW.ScanFirst() then return false, "scan" end
  if MW.SweepWork then MW.SweepWork() end   -- the count starts with the sweep, not with your own browsing before it
  sweep = { at = GetTime(), pages = 1, asked = GetTime(), seen = 0 }
  sending = true
  local ok, err = pcall(C_AuctionHouse.SendBrowseQuery, { searchString = "", sorts = SORTS, filters = {}, itemClassFilters = {} })
  sending = false
  if not ok then sweep = nil I.Log("sweep: %s", tostring(err)) return false, "busy" end
  return true
end

-- A page came: the next is asked for when the game allows, until it says that's all.
function AH.SweepPage()
  local s = sweep
  if not s then return end
  s.got = GetTime()
  s.seen = C_AuctionHouse.GetBrowseResults and #(C_AuctionHouse.GetBrowseResults() or {}) or s.seen
  if C_AuctionHouse.HasFullBrowseResults and C_AuctionHouse.HasFullBrowseResults() then return AH.SweepEnd(true) end
  s.more = true
  AH.SweepMore()
end

function AH.SweepMore()
  local s = sweep
  if not (s and s.more) or not AH.Ready() then return end
  if MW.ScanFirst and MW.ScanFirst() then return AH.SweepEnd(false) end   -- a full scan is due: it goes first
  -- flips go before the next page: a check or buy of ours out, one ready for your press, one waiting for its check.
  -- Each page takes the auction house's turn, and the owner, 6 Dec 2026: "in between sweeps it just seems like it is
  -- causing the AH to be too busy to buy stuff sometimes". For AH.SWEEP_YIELD at most, so a flip that can't go for
  -- another reason (or one you leave unbought) doesn't hold the sweep for good.
  local hold = MW.Flips and MW.Flips.SweepHold and MW.Flips.SweepHold()
  if hold then
    -- waited its most: on with the sweep, and not again until nothing's waiting
    if not s.yieldAt then I.Log("sweep: page %d waits for %s", s.pages + 1, hold) end
    s.yieldAt = s.yieldAt or GetTime()
    if GetTime() - s.yieldAt < AH.SWEEP_YIELD then return end
  else
    s.yieldAt = nil
  end
  s.more, s.pages, s.asked = false, s.pages + 1, GetTime()
  sending = true
  local ok = pcall(C_AuctionHouse.RequestMoreBrowseResults)
  sending = false
  if not ok then AH.SweepEnd(true, true) end
end

-- done false: cut off (you browsed, another add-on searched, the house closed); nobody is told.
-- short: it ended itself without reaching the end of the list (a page never came, or couldn't be asked for). It
-- counts as the last sweep, so the next waits its turn, and listeners are told it wasn't whole: before 11 Dec 2026
-- they weren't, and the first of a session went to the Forge as a full sweep with what one page had.
function AH.SweepEnd(done, short)
  local s = sweep
  if not s then return end
  sweep = nil
  local w = MW.SweepWork and MW.SweepWork()
  if w then I.Log("%s", w) end
  if not done then return end
  local whole = not short
  lastSweep = { at = GetTime(), took = GetTime() - s.at, seen = s.seen, pages = s.pages, whole = whole }
  if whole then I.Log("sweep: %d things in %d pages, %.1f s", s.seen, s.pages, lastSweep.took)
  else I.Log("sweep: page %d never came (%d things, %.1f s)", s.pages, s.seen, lastSweep.took) end
  for _, fn in ipairs(swept) do pcall(fn, lastSweep.took, s.seen, whole) end
end

C_Timer.NewTicker(0.25, function()
  local s = sweep
  if not s then return end
  if s.more then AH.SweepMore()
  elseif GetTime() - (s.asked or s.at) > AH.SWEEP_PAGE_WAIT then AH.SweepEnd(true, true) end
end)

function AH.StartCommodityPurchase(itemID, n) C_AuctionHouse.StartCommoditiesPurchase(itemID, n) end
function AH.ConfirmCommodityPurchase(itemID, n) C_AuctionHouse.ConfirmCommoditiesPurchase(itemID, n) end
function AH.CancelCommodityPurchase() C_AuctionHouse.CancelCommoditiesPurchase() end
function AH.BuyAuction(auctionID, buyout) C_AuctionHouse.PlaceBid(auctionID, math.floor(buyout)) end

---------------------------------------------------------------------------------------------------------------------
-- Selling

local DURATION = 2       -- 24 hours
local posted, errors = {}, {}
local posting            -- the post in flight: { id, n, unit, kind, loc, at }
function AH.OnPosted(fn) posted[#posted + 1] = fn end
function AH.OnError(fn) errors[#errors + 1] = fn end

-- The steps a price can take: an item auction in whole silver (WoW Forever refuses copper there, "Internal Auction
-- Error"); a commodity in copper where the client says it takes copper, else whole silver too.
function AH.Step(itemID, commodity)
  if commodity == nil and C_AuctionHouse.GetItemKeyInfo then
    local info = C_AuctionHouse.GetItemKeyInfo(C_AuctionHouse.MakeItemKey(itemID))
    commodity = info and info.isCommodity
  end
  local copper = C_AuctionHouse.SupportsCopperValues and C_AuctionHouse.SupportsCopperValues()
  return (commodity and copper) and 1 or 100
end

function AH.PostPrice(itemID, price, commodity)
  local step = AH.Step(itemID, commodity)
  return math.max(step, math.floor(price / step) * step)
end

-- The first unlocked stack of an item in your bags, and how many you have.
local function Find(itemID)
  local loc, have = nil, 0
  for bag = 0, NUM_BAG_SLOTS or 4 do
    for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
      local info = C_Container.GetContainerItemInfo(bag, slot)
      if info and info.itemID == itemID and not info.isLocked then
        have = have + (info.stackCount or 1)
        if not loc then loc = ItemLocation:CreateFromBagAndSlot(bag, slot) end
      end
    end
  end
  return loc, have
end

local function Kind(loc, itemID)
  if C_AuctionHouse.GetItemCommodityStatus and C_AuctionHouse.GetItemCommodityStatus(loc) == 2 then return "commodity" end
  local max = C_Item and C_Item.GetItemMaxStackSizeByID and C_Item.GetItemMaxStackSizeByID(itemID)
  return max == 1 and "single" or "stack"
end

local function Send(p, confirm)
  local A = C_AuctionHouse
  if p.kind == "commodity" then
    if confirm then return A.ConfirmPostCommodity(p.loc, DURATION, p.n, p.unit) end
    return A.PostCommodity(p.loc, DURATION, p.n, p.unit)
  end
  -- an item auction's buyout: each auction's for one that doesn't stack (n auctions), the stack's for one that does
  local buyout = p.kind == "stack" and p.unit * p.n or p.unit
  if confirm then return A.ConfirmPostItem(p.loc, DURATION, p.n, nil, buyout) end
  return A.PostItem(p.loc, DURATION, p.n, nil, buyout)
end

function AH.Post(itemID, n, unit)
  if not MW.S.ahOpen then return false, "The auction house is closed." end
  if not AH.Ready() then return false, "The auction house is busy. Press again in a moment." end
  local loc, have = Find(itemID)
  if not loc then return false, "None in your bags." end
  n = math.min(n, have)
  if C_AuctionHouse.IsSellItemValid and not C_AuctionHouse.IsSellItemValid(loc, false) then
    return false, "The auction house won't take that."
  end
  local kind = Kind(loc, itemID)
  local p = { id = itemID, n = n, kind = kind, loc = loc, unit = AH.PostPrice(itemID, unit, kind == "commodity"), at = GetTime() }
  posting = p
  I.Log("post %d x %s at %s (%s)", n, Name(itemID), MW.Money(p.unit), kind)
  local needs = Send(p, false)
  if needs then p.confirm = true return "confirm", p.unit end
  return true, p.unit
end

function AH.ConfirmPost()
  local p = posting
  if not (p and p.confirm) then return false end
  if not AH.Ready() then return false, "The auction house is busy. Press again in a moment." end
  p.confirm = nil
  Send(p, true)
  return true
end

function AH.Deposit(itemID, n, unit)
  if not MW.S.ahOpen then return nil end
  local loc = Find(itemID)
  if not loc then return nil end
  local ok, d
  if Kind(loc, itemID) == "commodity" then
    ok, d = pcall(C_AuctionHouse.CalculateCommodityDeposit, itemID, DURATION, n)
  else
    ok, d = pcall(C_AuctionHouse.CalculateItemDeposit, loc, DURATION, n)
  end
  return ok and d or nil
end

-- The deposit one of an item costs to post for 24 hours (given back when it sells, lost when it runs out or is taken
-- down). Asked of the game while the auction house is open (a stackable needn't be in your bags; anything else must
-- be), and kept: an item's deposit hardly changes. nil when it isn't known yet.
local DEPOSIT_KEEP = 7 * 86400
function AH.DepositEach(itemID)
  local d = I.DB()
  if not d then return nil end
  -- a neutral auction house asks its own deposits
  local key = MW.Neutral() and "neutralDeposits" or "deposits"
  d[key] = d[key] or {}
  local e = d[key][itemID]
  if e and I.Now() - (e.t or 0) < DEPOSIT_KEEP then return e.each end
  if not (MW.S.ahOpen and C_AuctionHouse) then return e and e.each or nil end
  local each
  local loc = Find(itemID)
  if loc and Kind(loc, itemID) ~= "commodity" and C_AuctionHouse.CalculateItemDeposit then
    local ok, v = pcall(C_AuctionHouse.CalculateItemDeposit, loc, DURATION, 1)
    if ok and type(v) == "number" then each = v end
  elseif C_AuctionHouse.CalculateCommodityDeposit then
    local ok, v = pcall(C_AuctionHouse.CalculateCommodityDeposit, itemID, DURATION, 20)
    if ok and type(v) == "number" then each = v / 20 end
  end
  if each then d[key][itemID] = { each = each, t = I.Now() } end
  return each or (e and e.each) or nil
end

---------------------------------------------------------------------------------------------------------------------
-- Your auctions: what's up, by item, kept for this character until the next look.

local function Mine()
  local d = I.DB()
  local me = MW.Me()
  d.chars = d.chars or {}
  d.chars[me] = d.chars[me] or {}
  return d.chars[me]
end

local ownedWanted
local function AskOwned()
  if not (MW.S.ahOpen and C_AuctionHouse and C_AuctionHouse.QueryOwnedAuctions) then return end
  if not AH.Ready() then ownedWanted = true return end
  ownedWanted = false
  C_AuctionHouse.QueryOwnedAuctions(SORTS)
end
AH.AskOwned = AskOwned

local function ReadOwned()
  local items, now = {}, I.Now()
  local list = C_AuctionHouse and C_AuctionHouse.GetOwnedAuctions and C_AuctionHouse.GetOwnedAuctions() or {}
  for _, a in ipairs(list) do
    local id = a.itemKey and a.itemKey.itemID
    if id and a.status ~= 1 then
      local e = items[id] or { n = 0, ends = 0 }
      e.n = e.n + (a.quantity or 1)
      e.ends = math.max(e.ends, now + (a.timeLeftSeconds or 0))
      items[id] = e
    end
  end
  local mine = Mine()
  mine.listed, mine.listedAt = items, now
  I.Log("your auctions: %d", #list)
  MW.Changed()
end

function AH.Listed(itemID)
  local mine = Mine()
  local e = mine.listed and mine.listed[itemID]
  if not e then return 0, mine.listedAt end
  if e.ends > 0 and I.Now() > e.ends then return 0, mine.listedAt end   -- ran out since
  return e.n, mine.listedAt
end

local sell = CreateFrame("Frame")
local sellHandlers = {
  AUCTION_HOUSE_SHOW = function() C_Timer.After(2, AskOwned) end,
  OWNED_AUCTIONS_UPDATED = ReadOwned,
  AUCTION_HOUSE_THROTTLED_SYSTEM_READY = function() if ownedWanted then AskOwned() end end,
  AUCTION_HOUSE_AUCTION_CREATED = function()
    local p = posting
    posting = nil
    if not p then return end
    local mine = Mine()
    mine.listed = mine.listed or {}
    local e = mine.listed[p.id] or { n = 0, ends = 0 }
    e.n, e.ends = e.n + p.n, math.max(e.ends, I.Now() + 24 * 3600)
    mine.listed[p.id] = e
    I.Log("posted %d x %s", p.n, Name(p.id))
    for _, fn in ipairs(posted) do pcall(fn, p.id, p.n, p.unit) end
    C_Timer.After(1, AskOwned)
  end,
  AUCTION_HOUSE_SHOW_ERROR = function(err)
    local util = rawget(_G, "AuctionHouseUtil")
    local text = util and util.GetErrorText and util.GetErrorText(err)
    text = (text and text ~= "") and text or "The auction house refused it."
    I.Log("auction house error %s: %s", tostring(err), text)
    if posting then posting = nil end
    for _, fn in ipairs(errors) do pcall(fn, text) end
  end,
  AUCTION_HOUSE_CLOSED = function() posting = nil end,
}
for e in pairs(sellHandlers) do sell:RegisterEvent(e) end
sell:SetScript("OnEvent", function(_, e, ...)
  local ok, err = pcall(sellHandlers[e], ...)
  if not ok then I.Log("%s error: %s", e, tostring(err)) if MW.Caught then MW.Caught(err, e) end end
end)
