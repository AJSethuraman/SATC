-- Vendor flips: auctions listed for less than a vendor pays for them. Bought, then sold to any vendor, each makes the
-- difference: buying costs no fee and a vendor takes none. Moved here from Craftwright on 6 Dec 2026. The owner: "let's
-- move the vendor flip options straight to MW, because it seems clunky with CW ... vendorflipping should be off by
-- default". In Craftwright the watch ran only while its own window or list was open, and waited behind its crafting
-- work. Here it runs whenever flips are on and the auction house is open, Craftwright or not.
--
-- Found in Marketwright's data: each item whose newest look (your full scan, a guildmate's, a search) has its lowest
-- under the vendor price, with how many are under it from your latest full scan's listings, or a search of ours since.
-- At the auction house a press checks it's still there, and the next buys it, never for more than a vendor pays.
--
-- The house takes one message at a time from all of us, so its turns go in this order:
--   1. the full scan (MW.ScanFirst: nothing in the background starts while one is due)
--   2. your own browsing and searching (sweeps wait AH.SWEEP_QUIET; the watch waits a few seconds)
--   3. a flip check or buy (a press waits for a busy house and goes first when it's free)
--   4. sweeps of the whole house's list, every F.SWEEP_EVERY seconds
--   5. the sales-measuring rotation (MW.Demand), which waits while anything here does (F.Waiting)
-- Craftwright's own clicked work (a price check, a post, a materials buy) says so with F.Hold, and flips wait for it.
--
--   Marketwright.Flips.On()                flips are on (off by default; /mw flips, or the settings)
--   Marketwright.Flips.Hold(source, on)    another add-on is using the house: flips wait (a hold lapses after 5 s
--                                          unless it's said again)
--   Marketwright.Flips.Out()               a flip check or buy is out at the house now
--   Marketwright.Flips.Busy()              that, or a press waiting for the house
--   Marketwright.Flips.Waiting()           that, or a sweep's find waiting to be checked
--   Marketwright.Flips.Refused(id)         a vendor won't buy it, whatever its price says
--   Marketwright.Flips.SellPrice(id)       what a vendor pays for one (nil: not known yet)
--   Marketwright.Flips.Press(byKey)        the Buy button and its key: the next step
--   Marketwright_FlipBuy()                 the key (Bindings.xml)

local MW = Marketwright
local I = MW.I
local F = { S = { books = {} } }
MW.Flips = F
local S = F.S

local FLIP_ROWS = 30     -- the most kept, the best first
local FLIP_FRESH = 60    -- seconds: a check this recent is what a press buys
local BOOK_FRESH = 30 * 60   -- our own search of an item counts as live this long
local WATCH_EVERY, WATCH_MAX, WATCH_NEAR, WATCH_LIST = 0.5, 300, 1.15, 60
local BG_GAP = 0.5       -- seconds between searches nobody pressed for
local WANT_KEEP = 20     -- seconds a press waits for a busy house
local HOLD_KEEP = 5      -- seconds a hold lasts unless it's said again
F.SWEEP_EVERY = 10       -- seconds between sweeps of the whole auction house's list
F.HOT_KEEP = 30          -- seconds a sweep's find waits to be checked before it's dropped
F.MISS_KEEP = 180        -- seconds a sweep's find whose check came back with nothing to buy isn't searched again,
                         -- unless it's listed lower than it was then
F.WATCH_RECENT = 24 * 3600
F.FLIP_FRESH = FLIP_FRESH

---------------------------------------------------------------------------------------------------------------------
-- Saved: MarketwrightDB.flips, made at login (after Craftwright's flips are carried over, F.CarryOver)

F.DEFAULTS = { on = false, flipMin = 100, flipMinGear = 1000 }

function F.DB()
  local d = F.ready and I.DB()
  return d and d.flips or nil
end
local function DB() return F.DB() end

function F.On() local d = DB() return d ~= nil and d.on == true and MW.On() end
-- Vendor flips on, or resell (Resell.lua): either keeps the panel, the watch and the checks going.
local function ResellOn() return MW.Resell and MW.Resell.On() or false end
function F.AnyOn() return F.FlipsOn() or ResellOn() end

---------------------------------------------------------------------------------------------------------------------
-- Helpers

local function Now() return I.Now() end
F.Now = Now
local function Log(...) I.Log(...) end
F.Log = Log

function F.Money(c)
  if not c then return "?" end
  c = c < 0 and -math.floor(-c + 0.5) or math.floor(c + 0.5)
  if c < 0 then return "-" .. MW.Money(-c) end
  return MW.Money(c)
end
local Money = F.Money

-- A gain or a loss with its sign: "+27s", "-10s". Money puts the "-" on a loss itself, so a "+" in front of it read
-- "+-10s" until 11 Dec 2026.
function F.Signed(c)
  if not c then return "+?" end
  c = c < 0 and -math.floor(-c + 0.5) or math.floor(c + 0.5)
  if c < 0 then return Money(c) end
  return "+" .. Money(c)
end
local Signed = F.Signed
-- What a sale made against what it cost, in words: "+27s over what they cost", "10s under what they cost".
local function OverCost(c)
  if c and math.floor(-c + 0.5) > 0 then return Money(-c) .. " under what they cost" end
  return Signed(c) .. " over what they cost"
end

function F.Ago(t)
  if not t then return "never" end
  local d = math.max(0, Now() - t)
  if d < 60 then return "just now" end
  if d < 3600 then return math.floor(d / 60) .. "m ago" end
  if d < 86400 then return math.floor(d / 3600) .. "h ago" end
  return math.floor(d / 86400) .. "d ago"
end

function F.Say(msg) I.Say(msg) end

-- A message on the flip list for a few seconds: what just happened.
function F.Msg(text, tone)
  S.msg = { text = text, tone = tone or "dim", untilT = GetTime() + 6 }
  Log("flips: %s", text)
  F.Changed()
end

local dirty = false
function F.Changed()
  if dirty then return end
  dirty = true
  C_Timer.After(0, function()
    dirty = false
    if F.UI and F.UI.Render then pcall(F.UI.Render) end
  end)
end

-- An item's name: the game's, kept once seen (MarketwrightDB.flips.names), so a row shows a name even when the game
-- hasn't loaded the item this session. "Item 1234" only when neither has it.
F.pending = {}
function F.ItemName(id)
  if not id then return "?" end
  local name = C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(id)
  if not name and C_Item and C_Item.GetItemInfo then name = C_Item.GetItemInfo(id) end
  local d = DB()
  if name then
    if d then d.names = d.names or {} d.names[id] = name end
    return name
  end
  if d and d.names and d.names[id] then return d.names[id] end
  F.pending[id] = true
  if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
  return "Item " .. id
end

function F.ItemIcon(id)
  if not id then return 134400 end
  return (C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(id)) or (GetItemIcon and GetItemIcon(id)) or 134400
end

function F.Count(id) return C_Item and C_Item.GetItemCount and C_Item.GetItemCount(id, false) or 0 end

local function AHOpen() return MW.S.ahOpen and true or false end
local function AHReady() return AHOpen() and MW.AH and MW.AH.Ready() end
F.AHReady = AHReady

---------------------------------------------------------------------------------------------------------------------
-- What a vendor pays, and how many go to a bag slot

-- How many to a bag slot, or nil when the game hasn't loaded the item yet. Kept once seen (stackSizes).
function F.StackSize(id)
  local n = C_Item and C_Item.GetItemMaxStackSizeByID and C_Item.GetItemMaxStackSizeByID(id)
  if not n and C_Item and C_Item.GetItemInfo then n = select(8, C_Item.GetItemInfo(id)) end
  local d = DB()
  if n and d and id then
    d.stackSizes = d.stackSizes or {}
    if d.stackSizes[id] ~= n then d.stackSizes[id] = n end
  elseif not n and d and d.stackSizes and id then
    n = d.stackSizes[id]
  end
  -- not loaded yet (most gear, until you've seen it): anything worn is one to a bag slot, which the game always knows
  if not n then
    local instant = C_Item and C_Item.GetItemInfoInstant or rawget(_G, "GetItemInfoInstant")
    local ok, _, _, _, slot = pcall(instant or error, id)
    if ok and type(slot) == "string" and slot ~= "" and slot ~= "INVTYPE_AMMO" and slot ~= "INVTYPE_THROWN"
       and slot ~= "INVTYPE_NON_EQUIP_IGNORE" then n = 1 end
  end
  return n
end

-- Items whose game data gives a vendor price that vendors won't pay: "The merchant doesn't want that item".
--   5530 Blinding Powder: the data says 1s 25c (Wowhead's Classic and Forever pages say the same), and a Forever
--        player's comment there, bought off the auction house to vendor: "The vendor does not want that item".
-- More are learned as you play: a vendor refusing one adds it to noVendor (F.NoVendor). Craftwright reads this list too.
F.NO_VENDOR = { [5530] = true }

function F.Refused(id)
  if not id then return false end
  if F.NO_VENDOR[id] then return true end
  local d = DB()
  return d ~= nil and d.noVendor ~= nil and d.noVendor[id] == true
end

function F.VendorPrice(id, sell)
  if F.Refused(id) then return 0 end
  return sell
end

-- A vendor refused an item: kept, so it never shows as a vendor flip or counts at a vendor's price again.
function F.NoVendor(id)
  local d = DB()
  if not (id and d) then return end
  d.noVendor = d.noVendor or {}
  local new = not d.noVendor[id] and not F.NO_VENDOR[id]
  d.noVendor[id] = true
  d.sellPrices = d.sellPrices or {}
  d.sellPrices[id] = 0
  if S.flips then S.flips = nil end
  if new then
    Log("vendor refused %s: kept as not sold to vendors", F.ItemName(id))
    local say = F.ItemName(id) .. ": vendors won't buy it, whatever its price says. It's off vendor flips for good."
    F.Msg(say, "bad")
    F.Say(say)
  end
  F.Changed()
end

-- What a vendor pays for one: the game's own figure (GetItemInfo's 11th answer, sellPrice), read again each session.
-- Until 7 Dec 2026 the first figure ever read was kept for good. Forever cut six new reagents (Bottled Screams and its
-- family, 273125 and 273127-273131) from 2g 50s to 50s, the saved 2g 50s stayed, and vendor flips said +2,479g for
-- buys that lost money, the check before buying included (the owner: "dude i lost like 50 gold"). Now the saved
-- figure stands in only until the game answers this session, a changed one replaces it, and a vendor that pays less
-- than the figure is believed (vendorPaid, F.FlipWatch). nil: not known yet (F.WantSellPrice asks for it).
local sellQueue, sellQueued, sellWaiting, sellNew, sellDone = {}, {}, {}, 0, {}
local SELL_BATCH = 10
local fresh = {}   -- [id] = true: the game's figure was read this session
local function KeepSell(id, sell)
  local d = DB()
  if not d then return end
  sell = F.VendorPrice(id, sell)
  fresh[id] = true
  d.sellPrices = d.sellPrices or {}
  local old = d.sellPrices[id]
  sellNew = sellNew + 1   -- read: the list is worked out again once the asking goes quiet
  if old ~= sell then
    d.sellPrices[id] = sell
    if old then
      Log("vendor price of %s is %s now, was %s", F.ItemName(id), Money(sell), Money(old))
      S.flips = nil
    end
  end
  F.StackSize(id)
end

function F.SellPrice(id)
  if F.Refused(id) then return 0 end
  local d = DB()
  if not fresh[id] then
    local sell = C_Item and C_Item.GetItemInfo and select(11, C_Item.GetItemInfo(id)) or nil
    if sell then KeepSell(id, sell) end
  end
  local known = d and d.sellPrices and d.sellPrices[id]
  local paid = d and d.vendorPaid and d.vendorPaid[id]
  if known and paid and paid < known then return paid end
  return known
end

-- Whether the vendor price was read from the game this session, not only remembered: nothing is bought without it.
function F.SellFresh(id) return F.Refused(id) or fresh[id] == true end

-- Every scan of yours: the game's vendor price of what it saw, read then, so what a flip pays and what a vendor pays
-- are of the same moment, and a change shows the scan it happened at (d.sellAt: the scan each was last read at). The
-- collector sends them to the Forge, which keeps when each one changed and tells every copy (MW.ForgeItems' vp). The
-- owner, 7 Dec 2026, after Bottled Screams: "why can we not save vendor price data when an item is scanned on the AH".
--   Read: what's already known (in sellPrices) and anything listed under what the game says a vendor pays. Only what
--   the game has loaded, where it can say (C_Item.IsItemDataCachedByID): never 30,000 asks of the server at once.
F.SCAN_READ = 400   -- items a tick
function F.ScanVendor(items, at)
  if type(items) ~= "string" or not at then return end
  local r = { ids = {}, low = {}, i = 0, at = at, read = {} }
  for sid, low in items:gmatch("(%d+),(%d+)[^\n]*") do
    local id = tonumber(sid)
    r.ids[#r.ids + 1], r.low[id] = id, tonumber(low)
  end
  S.vread = r
end
function F.PumpScanVendor()
  local r = S.vread
  local d = DB()
  if not (r and d) then return end
  local cached = C_Item and C_Item.IsItemDataCachedByID
  d.sellAt = d.sellAt or {}
  for _ = 1, F.SCAN_READ do
    r.i = r.i + 1
    local id = r.ids[r.i]
    if not id then
      S.vread = nil
      Log("vendor prices read at the scan: %d", #r.read)
      F.SendVendor(r)
      return
    end
    local known = d.sellPrices and d.sellPrices[id]
    local sell = (known or (cached and cached(id))) and C_Item.GetItemInfo and select(11, C_Item.GetItemInfo(id)) or nil
    if sell and (known or (r.low[id] or math.huge) < sell) then
      KeepSell(id, sell)
      d.sellAt[id] = r.at
      r.read[#r.read + 1] = id
    end
  end
end
-- The collector's reads to the Forge: what changed since last sent, and all of them once a day (an outbox the Forge
-- never had shouldn't lose a price for good).
function F.SendVendor(r)
  local d = DB()
  local R = MW.Record
  if not (d and R and R.Collector and R.Collector() and #r.read > 0) then return end
  d.vendorSent = d.vendorSent or {}
  local day = math.floor(r.at / 86400)
  local all = d.vendorSentDay ~= day
  local lines = {}
  for _, id in ipairs(r.read) do
    local sell = d.sellPrices[id]
    if sell and (all or d.vendorSent[id] ~= sell) then
      lines[#lines + 1] = id .. "," .. sell
      d.vendorSent[id] = sell
    end
  end
  d.vendorSentDay = day
  if #lines > 0 then R.Add("v", MW.MarketKey() .. "\t" .. r.at, lines) end
end

-- Whether a vendor price is in doubt, and why, so it's never suggested as a flip or bought on: nil when it isn't.
--   "market": the item usually sells for well under it (the Forge's usual, F.DOUBT_UNDER). If a vendor really paid
--     that, players would buy every one listed under it, so the price is wrong. Bottled Screams on 7 Dec 2026: 1,433
--     listed at 99s 85c and up, usually 1g 21s, against a remembered 2g 50s. It was suggested anyway, and the owner:
--     "the problem is the sale sure but it's also the fact that it was ever suggested".
--   "forge": the Forge's latest read of the vendor price, from any copy's scan, is lower than this one.
--   "vendor": a vendor visit sold it with others and the gold came up short, so which one paid less isn't known. Cleared
--     once a sale with it in pays in full, or after F.DOUBT_DAYS (the market check still stands then).
F.DOUBT_UNDER = 0.85
F.DOUBT_DAYS = 7
function F.Doubt(id, sell)
  local d = DB()
  local since = d and d.vendorDoubt and d.vendorDoubt[id]
  if since and (since == true or GetServerTime() - since < F.DOUBT_DAYS * 86400) then return "vendor" end
  local items = MW.ForgeItems and MW.ForgeItems()
  local e = items and items[id]
  -- the Forge has seen a vendor pay less (its latest read from any scan): the lower one stands until they agree
  local vp = type(e) == "table" and tonumber(e.vp)
  if sell and vp and vp < sell then return "forge" end
  local usual, sold = type(e) == "table" and tonumber(e.usual), type(e) == "table" and tonumber(e.sold)
  if sell and sell > 0 and usual and usual > 0 and (sold or 0) >= 1 and usual < sell * F.DOUBT_UNDER then return "market" end
  return nil
end

-- Vendor prices the game hasn't given this session: asked for a few at a time (all at once, the game drops most), and
-- kept as they come in. done() runs once some have come in and the asking has gone quiet.
function F.WantSellPrice(id, done)
  if not id or sellQueued[id] or (fresh[id] and F.StackSize(id)) then return end
  sellQueued[id] = true
  sellQueue[#sellQueue + 1] = id
  if done then sellDone[done] = true end
end
function F.SellArrived(id)
  if not (id and sellWaiting[id]) then return end
  sellWaiting[id] = nil
  local sell = C_Item.GetItemInfo and select(11, C_Item.GetItemInfo(id))
  if sell then KeepSell(id, sell) end
end
function F.PumpSellPrices()
  local d = DB()
  if not d then return end
  for _ = 1, SELL_BATCH do
    local id = table.remove(sellQueue)
    if not id then break end
    sellQueued[id] = nil
    if not (fresh[id] and F.StackSize(id)) then
      local sell = C_Item.GetItemInfo and select(11, C_Item.GetItemInfo(id))
      if sell then KeepSell(id, sell)
      else
        sellWaiting[id] = GetTime()
        if C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
      end
    end
  end
  local now = GetTime()
  for id, t in pairs(sellWaiting) do if now - t > 5 then sellWaiting[id] = nil end end
  if #sellQueue == 0 and not next(sellWaiting) and next(sellDone) then
    local fns = sellDone
    sellDone = {}
    if sellNew > 0 then
      sellNew = 0
      for fn in pairs(fns) do pcall(fn) end
    end
  end
end

---------------------------------------------------------------------------------------------------------------------
-- The minimums

-- What a flip must make, or nil when that kind is off. Something that stacks: the whole buy, one click (flipMin).
-- Gear: each one, a click each (flipMinGear), so 141 shoulders at 8c apiece aren't worth it however they add up.
function F.FlipFloor(single)
  local d = DB()
  if not d then return nil end
  local v
  if single then v = d.flipMinGear else v = d.flipMin end
  return v and math.max(1, v) or nil
end
function F.FlipsOn()
  local d = DB()
  return (F.On() and (d.flipMin or d.flipMinGear)) and true or false
end

-- Typed money: "2s", "50c", "1g 5s 3c" -> copper; "off", "0" or nothing -> false; anything else -> nil.
function F.ParseMoney(text)
  local t = (text or ""):lower():gsub(",", ""):gsub("^%s+", ""):gsub("%s+$", "")
  if t == "" or t == "off" or t == "0" then return false end
  local total, rest = 0, t
  for n, u in t:gmatch("(%d+)%s*([gsc])") do total = total + tonumber(n) * (u == "g" and 10000 or u == "s" and 100 or 1) end
  rest = rest:gsub("%d+%s*[gsc]", ""):gsub("%s", "")
  if rest ~= "" or not t:find("%d") then return nil end
  return total > 0 and total or false
end

-- The minimums in words: "stacks 1s, gear 10s each".
function F.FlipFloorText()
  local s, g = F.FlipFloor(false), F.FlipFloor(true)
  return "stacks " .. (s and Money(s) or "off") .. ", gear " .. (g and (Money(g) .. " each") or "off")
end

---------------------------------------------------------------------------------------------------------------------
-- The list

local function FlipMarket()
  if not (MW.Item and I.Market) then return nil end
  local ok, m = pcall(I.Market)
  if not (ok and m) then return nil end
  return m
end

-- What the list is worked out from: a new full scan (yours or a guildmate's) or another setting works it out again.
function F.FlipKey()
  local m = FlipMarket()
  local d = DB()
  if not (m and d) then return nil end
  return (m.prev and m.prev.t or 0) .. "/" .. (m.scanAt or 0) .. "/" .. tostring(d.flipMin) .. "/" .. tostring(d.flipMinGear)
    .. "/" .. tostring(d.on)
end

-- Listings { price (each), qty, own } under the vendor price: units, cost.
-- floor: for gear (one a click), only those that each make at least this much.
local function UnderVendor(list, sell, floor)
  local n, cost = 0, 0
  for _, l in ipairs(list or {}) do
    if not l.own and (l.price or 0) > 0 and l.price < sell and (not floor or sell - l.price >= floor) then
      n, cost = n + l.qty, cost + l.price * l.qty
    end
  end
  return n, cost
end

-- Works the list out, a little a frame, then calls done(list):
-- { key, at, rows, count (rows before the cut to FLIP_ROWS), total (their profit), unknown (items whose vendor price
--   the client doesn't know yet), asked, scanAt (your full scan's time), off, missing }
-- A row: { kind = "flip", id, sell (a vendor pays each), low (lowest each), n, cost, profit, t (when n and cost were
-- seen), src ("scan", "search", "live", or "low": only the lowest is known, n is nil and profit is one's) }.
-- A row you've checked or bought from keeps its state while its item stays on the list (a bought one until a newer
-- full scan).
function F.FindFlips(done)
  local m = FlipMarket()
  if not (m and DB()) then
    S.flips = { rows = {}, count = 0, total = 0, unknown = 0, asked = 0, missing = true }
    if done then done(S.flips) end
    return
  end
  local key = F.FlipKey()
  if S.flips and S.flips.key == key then if done then done(S.flips) end return end
  if S.flipJob then
    if done then S.flipJob.done[#S.flipJob.done + 1] = done end
    return
  end
  local job = { key = key, done = { done } }
  S.flipJob = job
  local old = {}
  for _, r in ipairs(S.flips and S.flips.rows or {}) do
    if r.live or (r.got and not r.done) or (r.done and (m.scanAt or 0) <= (r.doneAt or 0)) then old[r.id] = r end
  end
  local out = { key = key, rows = {}, count = 0, total = 0, unknown = 0, asked = 0, scanAt = m.prev and m.prev.t }
  local gearFloor = F.FlipFloor(true)
  local function body(yield)
    if not F.FlipsOn() then out.off = true return end
    local cand, seen, k = {}, {}, 0
    local function consider(id)
      if seen[id] then return end
      seen[id] = true
      k = k + 1
      if k % 400 == 0 then yield() end
      local low, listed, _, at = MW.Item(id)
      if not (low and (listed or 0) > 0) then return end
      local sell = F.SellPrice(id)
      -- a remembered price the game hasn't confirmed this session isn't a flip yet: it's asked for first
      if not sell or (low < sell and not F.SellFresh(id)) then
        out.unknown = out.unknown + 1
        out.asked = out.asked + 1
        F.WantSellPrice(id, F.FlipPricesIn)
      elseif sell > 0 and low < sell then
        local stack = F.StackSize(id)
        if not stack then
          -- not loaded: one to a slot or a stack isn't known, so it waits for the game rather than being guessed
          out.unknown = out.unknown + 1
          out.asked = out.asked + 1
          F.WantSellPrice(id, F.FlipPricesIn)
        elseif F.Doubt(id, sell) then
          out.doubted = (out.doubted or 0) + 1
          S.doubtSaid = S.doubtSaid or {}
          if not S.doubtSaid[id] then
            S.doubtSaid[id] = true
            Log("flips: %s left out, its vendor price %s is in doubt (%s)", F.ItemName(id), Money(sell), F.Doubt(id, sell))
          end
        elseif F.FlipFloor(stack == 1) then
          cand[id] = { sell = sell, low = low, at = at, single = stack == 1 }
        end
      end
    end
    local okI, items = pcall(I.Items)
    for id in pairs(okI and items or {}) do consider(id) end
    for id in pairs(m.searched or {}) do consider(id) end
    -- how many are under the vendor price: each listing of your latest full scan. Also each item's biggest listing,
    -- for the watch list's best case (F.FlipReach).
    local prev, lots, big = m.prev, {}, {}
    local csv = prev and prev.data and I.Unpack and I.Unpack(prev.enc, prev.data)
    if csv then
      local j = 0
      for sid, sc, sb in csv:gmatch("\n(%d+),(%d+),(%d+)") do
        j = j + 1
        if j % 20000 == 0 then yield() end
        local id, c = tonumber(sid), tonumber(sc)
        if c > (big[id] or 0) then big[id] = c end
        local e = cand[id]
        if e then
          local b = tonumber(sb)
          if b < e.sell * c and (not e.single or e.sell * c - b >= gearFloor) then
            local l = lots[e]
            if not l then l = { n = 0, cost = 0 } lots[e] = l end
            l.n, l.cost = l.n + c, l.cost + b
          end
        end
      end
    end
    if csv then
      local under = {}
      for id, e in pairs(cand) do
        local l = lots[e]
        if l then under[id] = e.sell * l.n - l.cost end
      end
      S.reach = { t = prev.t, big = big, under = under }
    end
    if not next(cand) then return end
    local now = Now()
    for id, e in pairs(cand) do
      local row = old[id]
      if not row then
        row = { kind = "flip", id = id, sell = e.sell, low = e.low, t = e.at, src = "low" }
        local b = S.books[id]
        if b and now - b.t < BOOK_FRESH and b.t >= (prev and prev.t or 0) then
          row.n, row.cost = UnderVendor(b.list, e.sell, e.single and gearFloor)
          row.t, row.src = b.t, "search"
        elseif lots[e] then
          row.n, row.cost = lots[e].n, lots[e].cost
          row.t, row.src = prev.t, "scan"
        end
        row.profit = row.n and (e.sell * row.n - row.cost) or (e.sell - e.low)
      end
      if row.done or row.gone or row.live or ((not row.n or row.n > 0) and row.profit >= F.FlipFloor(e.single)) then
        out.rows[#out.rows + 1] = row
        if not (row.done or row.gone) then out.total = out.total + (row.profit or 0) end
      end
    end
    table.sort(out.rows, function(a, b)
      if a.profit ~= b.profit then return (a.profit or 0) > (b.profit or 0) end
      return a.id < b.id
    end)
    out.count = #out.rows
    for i = #out.rows, FLIP_ROWS + 1, -1 do out.rows[i] = nil end
    for i, r in ipairs(out.rows) do r.ord = i end
  end
  local function finish(ok, err)
    if S.flipJob == job then S.flipJob = nil end
    if not ok then Log("vendor flips: %s", tostring(err)) end
    out.at = Now()
    S.flips = out
    Log("vendor flips: %d (+%s), %d vendor prices not known yet", out.count, Money(out.total), out.unknown)
    for _, fn in ipairs(job.done) do pcall(fn, out) end
    F.Changed()
  end
  if I.Run then
    I.Run("flips", body, finish)
  else
    local ok, err = pcall(body, function() end)
    finish(ok, err)
  end
end

-- Vendor prices came in: the list is worked out again (no more than every 10 seconds).
function F.FlipPricesIn()
  local fl = S.flips
  if not fl then return end
  local wait = 10 - (Now() - (fl.at or 0))
  C_Timer.After(math.max(0, wait), function() if S.flips == fl then fl.key = nil F.Changed() end end)
end

-- The most a search of a stackable could plausibly show, by your last full scan: what was under the vendor price then,
-- or its biggest listing at 15% under today's lowest, whichever is more. nil when the scan didn't have it.
function F.FlipReach(id, sell, low)
  local r = S.reach
  local big = r and r.big[id]
  if not big then return nil end
  return math.max(r.under[id] or 0, (sell - low / WATCH_NEAR) * big)
end

-- An item seen under a vendor's price (a sweep's find, or a check): watched for a day.
function F.FlipSeen(id)
  local d = DB()
  if not (d and id) then return end
  d.flipSeen = d.flipSeen or {}
  d.flipSeen[id] = Now()
end

-- Watched: stackables whose lowest is under what a vendor pays or near it (a search shows every listing, so how many
-- are under), and gear under it by at least a click's worth. A stackable whose best case can't make your minimum
-- isn't watched, until a newer full scan says it could. Only cloth and what was under a vendor's price in the last
-- day: the sweep sees every item's lowest about once a minute anyway. The owner chose this, 5 Dec 2026.
function F.FlipWatchList()
  local d = DB()
  if not (d and I.Items and MW.Item) then return {} end
  local ok, items = pcall(I.Items)
  local cand = {}
  local seen, now = d.flipSeen or {}, Now()
  for id, t in pairs(seen) do if now - t > F.WATCH_RECENT then seen[id] = nil end end
  for id in pairs(ok and items or {}) do
    local low, listed = MW.Item(id)
    local sell = d.sellPrices and d.sellPrices[id] and F.SellPrice(id)
    local single = (F.StackSize(id) or 1) == 1
    local floor = F.FlipFloor(single)
    if low and (listed or 0) > 0 and sell and sell > 0 and floor
       and ((not single and low < sell * WATCH_NEAR and (F.FlipReach(id, sell, low) or floor) >= floor)
            or (single and sell - low >= floor)) then
      if seen[id] or F.IsCloth(id) then cand[#cand + 1] = { id = id, r = low / sell } end
    end
  end
  table.sort(cand, function(a, b) if a.r ~= b.r then return a.r < b.r end return a.id < b.id end)
  local out = {}
  for i = 1, math.min(WATCH_MAX, #cand) do out[i] = cand[i].id end
  return out
end

-- Cloth (item class 7, Trade Goods; subclass 5, Cloth: GetItemInfoInstant's 6th and 7th answers, warcraft.wiki.gg
-- ItemType) is watched more often: every other search from the watch list. The owner, 5 Dec 2026: "i think cloth
-- needs a more frequent check than the rest to try and jump on it".
function F.IsCloth(id)
  local instant = C_Item and C_Item.GetItemInfoInstant or rawget(_G, "GetItemInfoInstant")
  if not instant then return false end
  local ok, _, _, _, _, _, class, sub = pcall(instant, id)
  return ok and class == 7 and sub == 5 or false
end

---------------------------------------------------------------------------------------------------------------------
-- Who else is using the house

local holds = {}
-- Another add-on (Craftwright) is doing something you pressed for at the auction house: a price check, a post, a buy.
-- Flips wait until it says it's done, or 5 seconds after it last said so. bg: only what's in the background waits
-- (the watch and sweeps), as for Craftwright's prices searched when the house opens; a press still goes.
function F.Hold(source, on, bg)
  source = source or "?"
  local key = source .. (bg and "/bg" or "")
  holds[key] = on and { t = GetTime(), source = source, bg = bg and true or nil } or nil
end
-- Who holds the house (nil: nobody). bgToo: a background-only hold counts too.
function F.Held(bgToo)
  for key, h in pairs(holds) do
    if GetTime() - h.t >= HOLD_KEEP then holds[key] = nil
    elseif bgToo or not h.bg then return h.source end
  end
  return nil
end

-- A flip check or buy is out at the auction house now: another add-on's buy or post waits for it.
function F.Out() return (S.quote or S.checking or S.flipBuy) and true or false end

-- A flip check or buy is out, or a press is waiting for the house.
function F.Busy()
  return (S.quote or S.checking or S.flipBuy or S.flipWant or S.selling) and true or false
end
-- That, or a sweep's find waiting to be checked: the sales-measuring rotation waits for these.
function F.Waiting()
  if F.Busy() then return true end
  if ResellOn() and MW.Resell.HotNext() then return true end
  if not F.FlipsOn() then return false end
  for _, t in pairs(S.flipHot or {}) do if GetTime() - t <= F.HOT_KEEP then return true end end
  return false
end

-- You're listing something (the auction house's Sell tab): our searches and sweeps wait, so the house takes your post
-- ("You're doing that too fast" when it can't). Also after the game said that, for a few seconds (S.bgQuiet).
function F.Selling()
  local f = rawget(_G, "AuctionHouseFrame")
  if type(f) ~= "table" then return false end
  for _, k in ipairs({ "CommoditiesSellFrame", "ItemSellFrame" }) do
    local s = rawget(f, k)
    if type(s) == "table" and s.IsVisible and s:IsVisible() then return true end
  end
  return false
end
function F.BgWait() return F.Selling() or GetTime() < (S.bgQuiet or 0) end
-- Our searches wait sec more seconds, and why (for the log, F.CheckBlocked): the reason is the one whose wait ends
-- last. Until 11 Dec 2026 your own browsing was logged as "the game said too fast".
function F.BgQuiet(sec, why)
  local till = GetTime() + sec
  if till > (S.bgQuiet or 0) or GetTime() >= (S.bgQuiet or 0) then S.bgQuiet, S.bgWhy = till, why end
end

-- The full scan is due and not asked for yet: a press waits for it to go (MW.ScanFirst), then goes.
local function ScanDue()
  return MW.ScanFirst and MW.ScanFirst() and not MW.S.asked or false
end

---------------------------------------------------------------------------------------------------------------------
-- The watch between full scans

-- What's holding up a flip's check, or nil when nothing is (the gaps between our own searches aren't a hold-up).
F.WAIT_LOG = 5   -- seconds a flip's check may wait before the log says why
function F.CheckBlocked(w)
  if w and w.cur then return "a check of ours still out" end
  if F.Busy() then return "a press or a buy still out" end
  local h = F.Held(true)
  if h then return h .. " is using the auction house" end
  local oq, who
  if MW.AH.OtherQuiet then oq, who = MW.AH.OtherQuiet() end   -- both answers: "a and f()" keeps only the first
  if oq then return tostring(who) .. " is searching" end
  if F.BgWait() then return F.Selling() and "you're selling" or S.bgWhy or "the game said too fast" end
  if MW.ScanFirst and MW.ScanFirst() then return "the full scan goes first" end
  if not AHReady() then return "the auction house not ready (a sweep page, or the server)" end
  if MW.AH.Busy and MW.AH.Busy() then return "another search still out" end
  return nil
end

-- A flip waiting for its check longer than F.WAIT_LOG: the log says what held it, once a wait, and when it went.
-- The owner, 6 Dec 2026: "it just does not auto check and queue up items when it gets super busy or something".
local function NoteWait(due, w)
  if not due then
    if S.waitLogged then Log("flips: the wait ended after %d s", math.floor(GetTime() - S.waitFrom)) end
    S.waitFrom, S.waitLogged = nil, nil
    return
  end
  S.waitFrom = S.waitFrom or GetTime()
  local why = F.CheckBlocked(w)
  if why and not S.waitLogged and GetTime() - S.waitFrom >= F.WAIT_LOG then
    S.waitLogged = why
    Log("flips: %s has waited %d s for its check: %s", F.ItemName(due), math.floor(GetTime() - S.waitFrom), why)
  end
end

function F.PumpFlipWatch()
  if not (AHOpen() and DB() and F.AnyOn()) then
    S.watch, S.waitFrom, S.waitLogged = nil, nil, nil
    F.FlipSweep()   -- flips off: the sweeps still go, for measuring
    return
  end
  F.FlipRows()   -- the list worked out again when the data's moved on
  local w = S.watch
  if not w or GetTime() - w.built > WATCH_LIST then
    -- worked out again each minute, carrying on from where it was: from the top each time, a long list's end was never
    -- reached (224 watched, about one search a second)
    w = { list = F.FlipsOn() and F.FlipWatchList() or {}, i = w and w.i or 0, built = GetTime(), next = (w and w.next) or 0, seen = w and w.seen or 0,
          fast = {}, isFast = {}, fi = w and w.fi or 0, lastGT = w and w.lastGT, lastId = w and w.lastId }
    for _, id in ipairs(w.list) do if F.IsCloth(id) then w.fast[#w.fast + 1], w.isFast[id] = id, true end end
    S.watch = w
  end
  if w.cur and GetTime() - w.cur.at > 8 then w.cur = nil end
  F.FlipSweep()
  NoteWait(F.FlipHotNext() or F.FlipRowNext(), w)
  if w.cur or GetTime() < w.next then return end
  local hot = F.FlipHotNext()
  local rowNext = not hot and F.FlipRowNext()
  -- a resell the sweep or a full scan found, else one on the panel due its look (Resell.lua's R.DueNext): after
  -- vendor flips, before the watch list
  local resell = not (hot or rowNext) and MW.Resell and (MW.Resell.HotNext() or MW.Resell.DueNext())
  if not hot and not rowNext and not resell and #w.list == 0 then return end
  -- a press, or another add-on's, goes first; the full scan before anything in the background
  if F.Busy() or F.Held(true) then return end
  if MW.AH.OtherQuiet and MW.AH.OtherQuiet() then return end   -- another add-on searching: as after a search of yours
  if GetTime() < (S.bgNext or 0) or F.BgWait() then return end
  if MW.ScanFirst and MW.ScanFirst() then return end
  if not AHReady() or (MW.AH.Busy and MW.AH.Busy()) then return end
  local id = hot or rowNext or resell
  if id and S.waitLogged then Log("flips: the check went after %d s", math.floor(GetTime() - S.waitFrom)) end
  if id then S.waitFrom, S.waitLogged = nil, nil end
  if hot then S.flipHot[hot] = nil
  elseif resell then MW.Resell.Searching(resell)
  elseif rowNext then
    S.flipAuto = S.flipAuto or {}
    S.flipAuto[rowNext] = GetTime()
  else
    -- round the watch list, past what's ready on the flip list already (checked just now); every other one cloth
    local ready = {}
    for _, r in ipairs(S.flips and S.flips.rows or {}) do if F.FlipIsReady(r) then ready[r.id] = true end end
    w.alt = not w.alt
    local list, at = w.list, "i"
    if w.alt and #w.fast > 0 then list, at = w.fast, "fi" end
    for _ = 1, #list do
      w[at] = w[at] % #list + 1
      id = list[w[at]]
      -- cloth has its own turns: not again in the others'
      if not (ready[id] or (at == "i" and w.isFast[id] and #w.fast < #w.list)) then break end
    end
  end
  w.cur, w.next = { id = id, at = GetTime(), hot = hot and true or nil }, GetTime() + WATCH_EVERY
  S.bgNext = GetTime() + BG_GAP
  MW.AH.Search(id)
end

-- A watched item's search came back: the list is worked out again (no more than every 15 seconds) when it's on it or
-- now under what a vendor pays.
function F.FlipWatched(id, ls, kind)
  local w = S.watch
  if not (w and w.cur and w.cur.id == id) then return end
  -- a sweep's find (F.FlipLooked), and the lowest price the sweep saw it at
  local low = w.cur.hot and S.flipLow and S.flipLow[id]
  if S.flipLow then S.flipLow[id] = nil end
  w.cur, w.seen, w.lastAt, w.lastGT, w.lastId = nil, w.seen + 1, Now(), GetTime(), id
  local sell = F.SellPrice(id) or 0
  local under = false
  for _, l in ipairs(ls or {}) do if not l.own and (l.price or 0) > 0 and l.price < sell then under = true break end end
  local onList
  for _, r in ipairs(S.flips and S.flips.rows or {}) do if r.id == id then onList = r end end
  -- a sweep's find with nothing to buy: remembered a while, so the next sweeps don't send it to be searched again
  local function Missed()
    if not low then return end
    S.flipMiss = S.flipMiss or {}
    S.flipMiss[id] = { b = low, t = GetTime() }
  end
  if not (under or onList) then Missed() return end
  -- what the search found is what a press buys now: ready, on top of the list
  if kind and S.flips and not S.flipBuy and not S.quote then
    pcall(F.FlipFound, id, ls, kind, onList)
    local ready
    for _, r in ipairs(S.flips and S.flips.rows or {}) do if r.id == id and F.FlipIsReady(r) then ready = true end end
    if ready then if S.flipMiss then S.flipMiss[id] = nil end else Missed() end
  end
  local fl = S.flips
  if not fl or fl.rebuildAt then return end
  fl.rebuildAt = true
  C_Timer.After(math.max(0, 15 - (Now() - (fl.at or 0))), function()
    if S.flips == fl then fl.key = nil F.Changed() end
  end)
end

-- The next row on the flip list to check by itself, so a press buys rather than checks: the top one not ready, not
-- done or gone, and not checked this way in the last FLIP_FRESH. Kept by item (S.flipAuto): the list is rebuilt.
-- The owner, 5 Dec 2026, on "Check Runecloth": "that is what i'm trying to skip".
function F.FlipRowNext()
  local now = GetTime()
  for _, r in ipairs(S.flips and S.flips.rows or {}) do
    local at = S.flipAuto and S.flipAuto[r.id]
    if not (r.done or r.gone or F.FlipIsReady(r)) and (not at or now - at >= FLIP_FRESH) then return r.id end
  end
  return nil
end

-- A row checked within FLIP_FRESH: a press buys it.
function F.FlipIsReady(r) return r and r.live and GetTime() - r.live.at < FLIP_FRESH and not (r.done or r.gone) or false end

-- The ready one that makes most (nil: none).
function F.FlipBestReady()
  local best
  for _, r in ipairs(S.flips and S.flips.rows or {}) do
    if F.FlipIsReady(r) and (not best or (r.profit or 0) > (best.profit or 0)) then best = r end
  end
  return best
end

-- The rows to show at the auction house (worked out again when the data's moved on), or none with flips off. The ones
-- ready to buy first; the rest keep their places (the most profit first, as worked out; one bought keeps its place).
function F.FlipRows()
  if not (AHOpen() and F.FlipsOn()) then return {} end
  local key = F.FlipKey()
  if key and not S.flipJob and not (S.flips and S.flips.key == key) then F.FindFlips() end
  local rows = S.flips and S.flips.rows or {}
  for i, r in ipairs(rows) do if not r.ord then r.ord = i end end
  table.sort(rows, function(a, b)
    local ra, rb = F.FlipIsReady(a), F.FlipIsReady(b)
    if ra ~= rb then return ra end
    if a.ord ~= b.ord then return a.ord < b.ord end
    if (a.profit or 0) ~= (b.profit or 0) then return (a.profit or 0) > (b.profit or 0) end
    return a.id < b.id
  end)
  return rows
end

-- Sweeps: the whole auction house's list, every F.SWEEP_EVERY seconds while you're there with flips on, or measuring
-- sales on (as it is unless turned off): the owner, 6 Dec 2026, "i thought we talked about doing some background
-- sweeping on all clients but the actual flip module is not on by default - data collection is good". With flips on,
-- anything in it listed under what a vendor pays (by a click's worth) is searched next, ahead of the watch list.
function F.SweepsOn()
  return F.AnyOn() or (MW.Demand and MW.Demand.On and MW.Demand.On()) and true or false
end
function F.FlipSweep()
  local A = MW.AH
  if not (A and A.Sweep and AHOpen() and DB() and F.SweepsOn()) then return end
  if MW.ScanFirst and MW.ScanFirst() then return end   -- a full scan is due: it goes first (MW.AH.Sweep says so too)
  if F.BgWait() or S.flipWant then
    if A.Sweeping() and A.SweepEnd then A.SweepEnd(false) end   -- its next pages would take your post's (or check's) turn
    return
  end
  if A.Sweeping() then return end
  local last = A.LastSweep()
  if (last and GetTime() - last < F.SWEEP_EVERY) or (S.sweepTried and GetTime() - S.sweepTried < F.SWEEP_EVERY) then return end
  if S.checking or S.quote or S.flipBuy or S.selling or F.Held(true) then return end
  S.sweepTried = GetTime()
  A.Sweep()
end

-- The auction house's list (a sweep, or you browsing): what's under a vendor's price goes to be searched.
function F.FlipLooked(ids)
  if not (AHOpen() and DB() and F.FlipsOn()) then return end
  S.flipHot = S.flipHot or {}
  local now = GetTime()
  for id, e in pairs(ids or {}) do
    if e.b and (e.q or 0) > 0 then
      local sell = F.SellPrice(id)
      if not sell then F.WantSellPrice(id)
      elseif sell > e.b then
        local single = (F.StackSize(id) or 1) == 1
        local gain = single and (sell - e.b) or (sell - e.b) * e.q
        local floor = F.FlipFloor(single)
        -- What its check would turn down anyway isn't searched: a vendor price in doubt, or one the game hasn't
        -- given this session (asked for; the next sweep finds it again). Nor what was just checked and had nothing
        -- worth a click (S.flipMiss), while it's listed no lower: the gain here is the best case, the lowest price
        -- times everything listed, so 1 unit a copper under with 500 above it looked like a find at every sweep, and
        -- went ahead of real flips each time.
        local miss = S.flipMiss and S.flipMiss[id]
        if floor and gain >= floor and not S.flipHot[id] then
          if F.Doubt(id, sell) then   -- never bought on, so never searched for
          elseif not F.SellFresh(id) then F.WantSellPrice(id)
          elseif miss and now - miss.t < F.MISS_KEEP and e.b >= miss.b then   -- checked just now: nothing to buy
          else
            local ready
            for _, r in ipairs(S.flips and S.flips.rows or {}) do if r.id == id and F.FlipIsReady(r) then ready = true end end
            if not ready then
              S.flipHot[id] = now
              S.flipLow = S.flipLow or {}
              S.flipLow[id] = e.b
            end
            F.FlipSeen(id)
          end
        end
      end
    end
  end
end

-- A flip on the list, or a sweep's find, waits for its check: a sweep's next page waits for it (MW.AH.SweepMore). A
-- sweep asks for a page the moment the house allows, so without this the checks only got the gaps: on 6 Dec 2026,
-- 7 flips after a full scan sat 43 seconds unchecked while a sweep ran, until pressed one by one.
-- What a sweep's next page waits for (MW.AH.SweepMore), or nil: a check, price or buy of ours out, a flip ready for
-- your press (so the press goes at once), or one waiting for its check.
function F.SweepHold()
  if not (AHOpen() and DB() and F.AnyOn()) then return nil end
  if S.checking or S.quote or S.flipBuy or S.flipWant then return "a check or buy of ours" end
  if F.FlipBestReady() or (ResellOn() and MW.Resell.Best()) then return "a flip ready to buy" end
  if F.CheckDue() then return "a flip's check" end
  return nil
end

function F.CheckDue()
  if not (AHOpen() and DB() and F.AnyOn()) then return false end
  return (F.FlipHotNext() or F.FlipRowNext() or (ResellOn() and MW.Resell.HotNext())) and true or false
end

-- The sweep's find waiting longest (none older than F.HOT_KEEP).
function F.FlipHotNext()
  local best, at
  for id, t in pairs(S.flipHot or {}) do
    if GetTime() - t > F.HOT_KEEP then S.flipHot[id] = nil
    elseif not at or t < at then best, at = id, t end
  end
  return best
end

-- A search of ours found an item under what a vendor pays: it's checked, so it goes on top of the list, ready to buy,
-- with a sound when it's new. row: its row already on the list, if it is.
function F.FlipFound(id, ls, kind, row)
  local fl = S.flips
  local sell = F.SellPrice(id) or 0
  if not fl or sell <= 0 then return end
  local onList = row ~= nil
  if not row then
    local low
    for _, l in ipairs(ls or {}) do if not l.own and (l.price or 0) > 0 and (not low or l.price < low) then low = l.price end end
    row = { kind = "flip", id = id, sell = sell, low = low, t = Now(), src = "live" }
  end
  local was, before = F.FlipIsReady(row), S.flipReady
  F.FlipLive(row, kind, ls, false, true)
  if not onList then
    local floor = F.FlipFloor(kind ~= "commodity")
    if not (row.live and floor) or (row.profit or 0) < floor then S.flipReady = before return end
    row.ord = 0
    table.insert(fl.rows, 1, row)
    fl.count, fl.total = (fl.count or 0) + 1, (fl.total or 0) + row.profit
  end
  if row.live and not was then
    Log("flip ready: %d x %d, +%s", row.n or 0, id, Money(row.profit or 0))
    F.FlipPing(row)
  end
  F.Changed()
end

---------------------------------------------------------------------------------------------------------------------
-- The flip sound

-- The flip sounds to choose from in settings: the game's own, by the ids in its SOUNDKIT table (Blizzard's UI source,
-- the forever branch, SoundKitConstants.lua). The first is the default.
F.FLIP_SOUNDS = {
  { 12889, "Alarm clock" },     -- ALARM_CLOCK_WARNING_3
  { 8960, "Ready check" },      -- READY_CHECK
  { 18019, "Friend online" },   -- UI_BNET_TOAST
  { 31578, "Epic loot" },       -- UI_EPICLOOT_TOAST
  { 120, "Coins" },             -- LOOT_WINDOW_COIN_SOUND
  { 3175, "Map ping" },         -- MAP_PING
}
local PING = 3175

-- The chosen flip sound: its id and name, or nil when it's off.
function F.FlipSound()
  local d = DB()
  if d and d.flipSound == false then return nil end
  for _, s in ipairs(F.FLIP_SOUNDS) do
    if d and s[1] == d.flipSoundKit then return s[1], s[2] end
  end
  return F.FLIP_SOUNDS[1][1], F.FLIP_SOUNDS[1][2]
end

-- Settings: the next sound in the list (after the last, off; after off, the first), played so it's heard.
function F.NextFlipSound(back)
  local d = DB()
  if not d then return end
  local list, at = F.FLIP_SOUNDS, #F.FLIP_SOUNDS + 1   -- the place after the last is off
  local cur = F.FlipSound()
  for i, s in ipairs(list) do if s[1] == cur then at = i end end
  at = (at - 1 + (back and -1 or 1)) % (#list + 1) + 1
  if at > #list then d.flipSound = false
  else d.flipSound, d.flipSoundKit = nil, list[at][1] F.PlayFlipSound(list[at][1]) end
  F.Changed()
end

-- On the Master channel, so it's heard with the game's sound effects turned down. A sound the game won't play falls
-- back to the map ping.
function F.PlayFlipSound(kit)
  if not PlaySound then return end
  local ok, will = pcall(PlaySound, kit, "Master")
  if kit ~= PING and (not ok or will == false) then pcall(PlaySound, PING, "Master") end
end

-- The flip sound, not twice in a second. row: the flip it's for. Heard once per flip: again only when more are listed
-- under the vendor price than were heard. The owner, 5 Dec 2026: "i am hearing a notification ... nothing changed".
function F.FlipPing(row)
  local kit = F.FlipSound()
  if not kit or not PlaySound then return end
  if row and row.id then
    S.flipHeard = S.flipHeard or {}
    local h = S.flipHeard[row.id]
    if h and (row.n or 0) <= h then return end
    S.flipHeard[row.id] = row.n or 0
  end
  if GetTime() - (S.flipSoundAt or -10) < 1 then return end
  S.flipSoundAt = GetTime()
  F.PlayFlipSound(kit)
end

---------------------------------------------------------------------------------------------------------------------
-- Checking and buying

-- A check of one flip came back: what's under the vendor price now, and what a press buys. Your own listings don't
-- count. An item auction is bought whole (or one of a group of a non-stacking item), the one that makes most first.
function F.FlipLive(row, kind, ls, go, quiet)
  if row.kind == "resell" then return MW.Resell.Live(row, kind, ls, go, quiet) end
  -- the price from the game this session, or nothing is under it: a remembered one cost the owner gold, 7 Dec 2026
  local sell = F.SellFresh(row.id) and F.SellPrice(row.id) or 0
  if sell == 0 and not F.Refused(row.id) then F.WantSellPrice(row.id, F.FlipPricesIn) end
  if sell > 0 and F.Doubt(row.id, sell) then sell = 0 end   -- never bought on a vendor price in doubt
  row.sell = sell
  local live = { at = GetTime(), kind = kind, n = 0, cost = 0, auctions = {}, ladder = {} }
  local floor, small = F.FlipFloor(true) or math.huge, 0   -- gear: each auction a click
  for _, l in ipairs(ls or {}) do
    if not l.own and (l.price or 0) > 0 and l.price < sell then
      if kind == "commodity" then
        live.n, live.cost = live.n + l.qty, live.cost + l.price * l.qty
        live.ladder[#live.ladder + 1] = { price = l.price, qty = l.qty }
      elseif l.auctionID then
        local a = l.each and { auctionID = l.auctionID, pay = l.price, units = 1, left = l.qty }
          or { auctionID = l.auctionID, pay = l.buyout or l.price * l.qty, units = l.qty, left = 1 }
        if a.pay < sell * a.units and sell * a.units - a.pay < floor then
          small = small + a.left   -- under the vendor price, but not worth a click
        elseif a.pay < sell * a.units then
          live.auctions[#live.auctions + 1] = a
          live.n, live.cost = live.n + a.units * a.left, live.cost + a.pay * a.left
        end
      end
    end
  end
  -- a stack is one buy: all of it under the vendor price must make the stack minimum, or none is worth the click.
  -- It used to take whatever was under: on 6 Dec a row the sweep had seen at +1s 6c was checked at +22c and bought.
  local sfloor = kind == "commodity" and F.FlipFloor(false)
  if sfloor and live.n > 0 and sell * live.n - live.cost < sfloor then
    small, floor = live.n, sfloor
    live.n, live.cost, live.ladder = 0, 0, {}
  end
  table.sort(live.auctions, function(a, b) return sell * a.units - a.pay > sell * b.units - b.pay end)
  table.sort(live.ladder, function(a, b) return a.price < b.price end)
  row.n, row.cost, row.profit, row.t, row.src = live.n, live.cost, sell * live.n - live.cost, Now(), "live"
  row.noDirect = nil   -- checked: a straight buy may go again once this goes stale
  -- fewer under the price than were heard (bought, or someone else got them): more again is news
  local heard = S.flipHeard and S.flipHeard[row.id]
  if heard and live.n < heard then S.flipHeard[row.id] = live.n > 0 and live.n or nil end
  if live.n == 0 then
    -- gear checks come back empty most (the owner, 6 Dec 2026: "it is the gear that fails the most"): what was
    -- expected and what the search saw, to learn why
    if kind ~= "commodity" then
      local low
      for _, l in ipairs(ls or {}) do if not l.own and (not low or l.price < low) then low = l.price end end
      Log("flip gone: %s, expected %s each (a vendor pays %s), the search saw %d with a buyout, lowest %s, %d bid only",
        F.ItemName(row.id), Money(row.low or 0), Money(sell or 0), #(ls or {}), low and Money(low) or "none",
        ls and ls.bidOnly or 0)
    end
    row.gone, row.live = true, nil
    if S.flipReady == row then S.flipReady = nil end
    if quiet then F.Changed() return end
    F.Msg(small > 0 and floor < math.huge and ("None worth " .. Money(floor) .. " a click now: " .. F.ItemName(row.id))
      or ("None under the vendor price now: " .. F.ItemName(row.id)), "bad")
  else
    row.live = live
    F.FlipSeen(row.id)
    -- the one that makes most is what a press buys
    local fr = S.flipReady
    -- a vendor flip goes before a resell (Resell.lua)
    if not (quiet and fr and fr ~= row and fr.kind ~= "resell" and fr.live and GetTime() - fr.live.at < FLIP_FRESH
            and (fr.profit or 0) >= row.profit) then
      S.flipReady = row
    end
    -- a stackable checked by a press: its price is asked for straight away (paid by itself when the game allows)
    local d = DB()
    if go and kind == "commodity" and not (d and d.startByClick) then F.FlipDo(row) end
  end
  F.Changed()
end

-- What a press on a flip buys now: units, what it costs, what a vendor pays for them, the auction (gear), and whether
-- that's only part, as much as your gold pays for. 0 units: not enough gold for one. nil: it needs a check first.
function F.FlipOffer(row)
  local live = row and row.live
  if not (live and GetTime() - live.at < FLIP_FRESH) or row.done or row.gone then return nil end
  local money = GetMoney and GetMoney() or math.huge
  if live.kind == "commodity" then
    if live.cost <= money then return live.n, live.cost, row.sell * live.n, nil, false end
    local n, cost = 0, 0
    for _, l in ipairs(live.ladder or {}) do
      local take = math.min(l.qty, math.floor((money - cost) / l.price))
      if take > 0 then n, cost = n + take, cost + take * l.price end
      if take < l.qty then break end
    end
    return n, cost, row.sell * n, nil, true
  end
  if not live.auctions[1] then return nil end
  local any
  for i, a in ipairs(live.auctions) do
    if a.left - (a.bids or 0) > 0 then
      any = true
      if a.pay <= money then return a.units, a.pay, row.sell * a.units, a, i > 1 end
    end
  end
  if not any then return nil end
  return 0, 0, 0, nil, true
end

-- A stack on the list that isn't checked lately can go straight to the game's price for what was last seen under the
-- vendor price: the quote is the check (bought only if a vendor still pays your minimum more than it costs). n, cost,
-- worth; nil when it can't. The owner, 5 Dec 2026: "why do i have to check then buy".
function F.FlipDirect(row)
  if not row or row.kind == "resell" or row.noDirect or row.done or row.gone or not (row.n and row.n > 0 and row.cost) then return nil end
  local b = S.books[row.id]
  local commodity = b and b.commodity
  if commodity == nil and C_AuctionHouse and C_AuctionHouse.GetItemKeyInfo and C_AuctionHouse.MakeItemKey then
    local ok, info = pcall(function() return C_AuctionHouse.GetItemKeyInfo(C_AuctionHouse.MakeItemKey(row.id)) end)
    if ok and info then commodity = info.isCommodity end
  end
  if not commodity then return nil end
  local worth = (F.SellPrice(row.id) or row.sell or 0) * row.n
  local floor = F.FlipFloor(false)
  if not floor or worth - row.cost < floor or GetMoney() < row.cost then return nil end
  return row.n, row.cost, worth
end

-- A stack's price asked of the game (C_AuctionHouse.StartCommoditiesPurchase); COMMODITY_PRICE_UPDATED says it.
function F.StartPurchase(id, n, expect)
  if not AHOpen() or S.quote then return end
  S.quote = { id = id, n = n, expect = expect, at = GetTime() }
  Log("flip quote %d x %d (expect %s)", n, id, tostring(expect))
  MW.AH.StartCommodityPurchase(id, n)
end

function F.ConfirmPurchase()
  local q = S.quote
  if not (q and q.total) or q.confirmed or GetTime() < (q.readyAt or 0) then return end
  if GetMoney() < q.total then
    pcall(MW.AH.CancelCommodityPurchase)
    S.quote = nil
    F.Msg("Not enough gold for that.", "bad")
    return
  end
  q.confirmed, q.at = true, GetTime()
  Log("flip confirm %d x %d for %s", q.n, q.id, Money(q.total))
  MW.AH.ConfirmCommodityPurchase(q.id, q.n)
end

function F.CancelPurchase(why)
  if S.quote and not S.quote.confirmed then pcall(MW.AH.CancelCommodityPurchase) end
  S.quote = nil
  if why then F.Msg(why, "bad") end
end

-- A press on a flip: a check first (is it still there, at what), then buying what the check found. A stack not
-- checked lately goes straight to the price instead (F.FlipDirect).
function F.FlipDo(row)
  if not (row and AHOpen()) then return end
  -- gear: the next auction of the same one is bid on without waiting for the last to be confirmed (they go fast)
  local more = S.flipBuy and S.flipBuy.row == row and row.live and row.live.kind ~= "commodity"
  if S.quote or S.checking or F.Held() or (S.flipBuy and not more) then
    if not (S.quote or S.flipBuy or row.done or row.gone) then
      -- a check of ours out (another row's, or in the background), or another add-on's turn: the press waits and goes
      -- the moment the house is free (F.PumpFlipWant), ahead of the background, rather than being turned away. The
      -- owner, 6 Dec 2026: "i have to like spam the button/hot key for it to actually buy".
      S.flipWant = { row = row, at = GetTime() }
      F.Msg(F.ItemName(row.id) .. " next, when the auction house is free.", "dim")
      F.Changed()
      return
    end
    F.Msg("Waiting for the auction house on the last one.", "warn")
    return
  end
  if S.flipWant and S.flipWant.row == row then S.flipWant = nil end   -- pressed again once free: this is it, not twice
  if row.done or row.gone then return end
  local n, pay, _, a, part = F.FlipOffer(row)
  if not n and more then F.Msg("Waiting for the auction house on the ones bid on.", "warn") return end
  if not n and AHReady() and not ScanDue() then
    local dn, dcost, dworth = F.FlipDirect(row)
    if dn then
      if S.flipReady == row then S.flipReady = nil end
      Log("flip: straight to the price, %d x %d (seen at %s)", dn, row.id, Money(dcost))
      F.StartPurchase(row.id, dn, dcost)
      if S.quote then
        S.quote.flip = { row = row, worth = dworth, expect = dworth - (F.FlipFloor(false) or 0), direct = true }
      end
      F.Changed()
      return
    end
  end
  if not n then
    if not AHReady() or ScanDue() then
      -- busy: the check waits and goes as soon as the house is free (F.PumpFlipWant), ahead of anything in the
      -- background. It used to say "Click again in a moment", 26 times in 30 seconds on 5 Dec.
      S.flipWant = { row = row, at = GetTime() }
      F.Msg("Checking " .. F.ItemName(row.id) .. " when the auction house is free.", "dim")
      F.Changed()
      return
    end
    F.FlipCheck(row)
    return
  end
  if n == 0 then F.Msg("Not enough gold for one.", "bad") return end
  S.flipReady = nil
  if row.live.kind == "commodity" then
    F.StartPurchase(row.id, n, pay)
    if S.quote then
      S.quote.flip = { row = row, worth = row.sell * n, expect = pay, part = part or nil, all = row.live.n, allCost = row.live.cost,
                       resell = row.kind == "resell" or nil, least = row.kind == "resell" and MW.Resell.Least() or nil }
    end
  else
    a.bids = (a.bids or 0) + 1
    local fb = S.flipBuy or { row = row, n = 0 }
    fb.n, fb.a, fb.at = fb.n + 1, a, GetTime()
    S.flipBuy = fb
    Log("flip: buy auction %s of %d x %d for %s", tostring(a.auctionID), a.units, row.id, Money(a.pay))
    MW.AH.BuyAuction(a.auctionID, a.pay)
  end
  F.Changed()
end

-- A flip's check: is it still there, at what. waited: it waited for the house, so its answer plays the flip sound when
-- there's something to buy (you may have looked away).
function F.FlipCheck(row, waited)
  if S.flipReady == row then S.flipReady = nil end
  S.checking = { id = row.id, at = GetTime(), flip = row, go = true, waited = waited }
  MW.AH.Search(row.id)
  F.Changed()
end

-- A check that waited for a busy house: sent the moment it's free, before any search in the background. Dropped after
-- 20 seconds, when you leave, or when the row's done.
function F.PumpFlipWant()
  local w = S.flipWant
  if not w then return end
  if not AHOpen() or GetTime() - w.at > WANT_KEEP or w.row.done or w.row.gone then
    S.flipWant = nil
    if AHOpen() and not (w.row.done or w.row.gone) then F.Msg("The auction house stayed busy. Press again to check.", "warn") end
    F.Changed()
    return
  end
  if S.quote or S.checking or S.flipBuy or F.Held() or not AHReady() or ScanDue() then return end
  S.flipWant = nil
  -- ready already (its check came back while the press waited): bought as if pressed now; else checked first. But not
  -- where the game has said it wants a press for that step (startByClick for a stack's price, bidByClick for gear's
  -- bid, both learned in Blocked): this runs from the timer, with no press behind it, so there the row is put up as
  -- the one a press buys, with the flip sound.
  if not F.FlipIsReady(w.row) then F.FlipCheck(w.row, true) return end
  local d = DB()
  local stack = w.row.live.kind == "commodity"
  if d and ((stack and d.startByClick) or (not stack and d.bidByClick)) then
    S.flipReady = w.row
    F.FlipPing(w.row)
    F.Msg(F.ItemName(w.row.id) .. " ready. Press to buy.", "good")
    return
  end
  F.FlipDo(w.row)
end

-- An item auction bought (or the answer that it was).
function F.FlipBought(auctionID)
  local fb = S.flipBuy
  if not fb then return false end
  local row, live = fb.row, fb.row.live
  -- which of the bids out it was (several go out back to back for gear)
  local a = fb.a
  if auctionID and a.auctionID ~= auctionID then
    a = nil
    for _, x in ipairs(live and live.auctions or {}) do if x.auctionID == auctionID and (x.bids or 0) > 0 then a = x break end end
    if not a then return false end
  end
  a.bids = math.max(0, (a.bids or 1) - 1)
  fb.n = (fb.n or 1) - 1
  if fb.n <= 0 then S.flipBuy = nil end
  a.left = a.left - 1
  row.got, row.spent = (row.got or 0) + a.units, (row.spent or 0) + a.pay
  F.FlipNoteBuy(row.id, a.units, a.pay)
  if live then
    live.n, live.cost, live.at = live.n - a.units, live.cost - a.pay, GetTime()
    if a.left <= 0 then
      for i, x in ipairs(live.auctions) do if x == a then table.remove(live.auctions, i) break end end
    end
  end
  row.n = live and live.n or 0
  row.cost = live and live.cost or 0
  row.profit = row.sell * row.n - row.cost
  if not (live and #live.auctions > 0) then row.done, row.doneAt, row.live = true, Now(), nil else S.flipReady = row end
  if row.done then S.flipBuy = nil if S.flipReady == row then S.flipReady = F.FlipBestReady() end end
  Log("flip: bought %d x %d for %s", a.units, row.id, Money(a.pay))
  F.Msg("Bought " .. a.units .. " " .. F.ItemName(row.id) .. ": " .. Signed(row.sell * a.units - a.pay) .. " at a vendor", "good")
  return true
end

-- Buying them one after another, in the list's order: each press does the next one.
function F.FlipRun(on)
  S.flipRun = on and true or nil
  F.Changed()
end

-- The next flip and whether a press does it now. The ready one that makes most first (checked in the last minute),
-- else the next on the list (a press checks it). { row, n, pay, gain, can, why, direct }: can is false while the house
-- is still on the last one (why says so); nil when there's nothing left to flip.
function F.FlipNext()
  if not AHOpen() then return nil end
  local row = F.FlipBestReady()
  if not row then
    for _, r in ipairs(S.flips and S.flips.rows or {}) do if not (r.done or r.gone) then row = r break end end
  end
  if not row and ResellOn() then row = MW.Resell.Next() end   -- a resell: the ready one, else the next to check
  if not row then return nil end
  local out = { row = row }
  local fb = S.flipBuy
  local more = fb and fb.row == row and row.live and row.live.kind ~= "commodity"
  local n, pay, worth = F.FlipOffer(row)
  if not n then
    n, pay, worth = F.FlipDirect(row)
    out.direct = n and true or nil
  end
  out.n, out.pay, out.gain = n, pay, n and n > 0 and (worth - pay) or nil
  if S.quote or S.checking or (fb and not more) then out.why = "the last one"
  elseif F.Held() then out.why = F.Held()
  elseif not AHReady() or ScanDue() then out.why = "the auction house"
  elseif n == 0 then out.why = "gold"
  end
  out.can = out.why == nil
  return out
end

function F.FlipQuick()
  local a = F.FlipNext()
  -- a check can wait for a busy house (F.FlipDo queues it); a buy can't, the game wants the press for that
  local wait = a and (not a.n or a.direct) and a.why == "the auction house"
  if not (a and (a.can or wait)) then return false end
  Log("quick buy: %s %d", a.n and "buy" or (wait and "check when free" or "check"), a.row.id)
  F.FlipDo(a.row)
  return true
end

-- While buying them one after another: the next one, and where you are in the list.
function F.FlipRunAction()
  if not (S.flipRun and AHOpen()) then return nil end
  local rows = S.flips and S.flips.rows or {}
  local row, k = nil, 0
  for i, r in ipairs(rows) do
    if not (r.done or r.gone) then row, k = r, i break end
  end
  if not row then
    S.flipRun = nil
    F.Msg("Vendor flips: all done here.", "good")
    return nil
  end
  local n, pay = F.FlipOffer(row)
  if not n then n, pay = F.FlipDirect(row) end
  return { kind = "primary", label = "Vendor flips: " .. k .. " of " .. #rows, id = row.id,
           sub = (n and n > 0) and ("Buy " .. n .. " " .. F.ItemName(row.id) .. " for " .. Money(pay))
                 or ("Check " .. F.ItemName(row.id) .. " is still listed"),
           run = function() F.FlipDo(row) end }
end

-- What's going on with a buy, for the Buy button: { kind, label, sub, id, run, key }, or nil with nothing under way.
-- key false: only a click on the button does it (the game wants a click to pay).
function F.Action()
  local q = S.quote
  if q then
    local name = F.ItemName(q.id)
    if q.confirmed then return { kind = "busy", label = "Buying " .. q.n .. " " .. name, sub = "Waiting for the auction house", id = q.id } end
    if not q.total then return { kind = "busy", label = "Getting a price", sub = q.n .. " " .. name, id = q.id } end
    if q.auto then return { kind = "busy", label = "Buying " .. q.n .. " " .. name, sub = "Paying " .. Money(q.total) .. ": " .. q.n .. " " .. name, id = q.id } end
    local worth = q.flip and q.flip.worth or q.total
    local p = q.flip and q.flip.resell and q.flip.row.plan
    return { kind = "confirm", label = "Pay " .. Money(q.total) .. ": " .. q.n .. " " .. name,
             sub = p and ("Relist at " .. Money(p.relist) .. ": " .. Signed(worth - q.total) .. "." .. MW.Resell.SpendNote(q.total)
               .. " Click to buy.")
               or ("A vendor pays " .. Money(worth) .. ": " .. Signed(worth - q.total) .. ". Click to buy."),
             id = q.id, run = F.ConfirmPurchase, key = false }
  end
  if S.checking then
    return { kind = "busy", label = "Checking " .. F.ItemName(S.checking.id), sub = "On the auction house", id = S.checking.id }
  end
  local fb = S.flipBuy
  if fb then
    local id = fb.row.id
    -- gear: the next one can be bid on while the last is out
    local n, pay, worth = F.FlipOffer(fb.row)
    if n and n > 0 and fb.row.live and fb.row.live.kind ~= "commodity" then
      return { kind = "confirm", label = "Buy " .. n .. " more " .. F.ItemName(id) .. " for " .. Money(pay),
               sub = "A vendor pays " .. Money(worth) .. ": " .. Signed(worth - pay) .. ". " .. fb.n .. " bid on, waiting for the house",
               id = id, run = function() F.FlipDo(fb.row) end }
    end
    return { kind = "busy", label = "Buying " .. F.ItemName(id), sub = "Waiting for the auction house", id = id }
  end
  local runA = not S.flipReady and F.FlipRunAction()
  if runA then return runA end
  local fr = S.flipReady
  if fr and AHOpen() then
    local n, pay, worth, _, part = F.FlipOffer(fr)
    if n and n > 0 then
      local all = fr.live and fr.live.kind == "commodity" and part and fr.live.n
      local p = fr.kind == "resell" and fr.plan
      return { kind = "confirm", label = "Buy " .. n .. (all and (" of " .. all) or "") .. " " .. F.ItemName(fr.id) .. " for " .. Money(pay),
               sub = p and ("Relist at " .. Money(p.relist) .. ": " .. Signed(worth - pay) .. "." .. MW.Resell.SpendNote(pay))
                 or part and ("What your gold buys. A vendor pays " .. Money(worth) .. ": " .. Signed(worth - pay))
                 or ("A vendor pays " .. Money(worth) .. ": " .. Signed(worth - pay) .. ". Click to buy."),
               id = fr.id, run = function() F.FlipDo(fr) end }
    end
  end
  return nil
end

-- The Buy button, and its key: the next step. A buy under way (a price to pay, gear to bid on again, the walk down
-- the list) goes on; otherwise the quick buy: the most profit ready first, else a check of the next.
function F.Press(byKey)
  if not (F.ready and MW.On() and AHOpen()) then return false end
  if S.quote or S.flipBuy or (S.flipRun and not S.flipReady) then
    local a = F.Action()
    if not (a and a.run) then return false end
    if byKey and a.key == false then F.Msg("Click Buy to pay for this one.", "warn") return false end
    a.run()
    F.Changed()
    return true
  end
  local did = F.FlipQuick()
  if did then F.Changed() end
  return did
end

BINDING_HEADER_MARKETWRIGHT = "Marketwright"
BINDING_NAME_MARKETWRIGHT_FLIPBUY = "Vendor flips: buy the next"

function Marketwright_FlipBuy()
  local ok, did = pcall(F.Press, true)
  if not ok then Log("flip key: %s", tostring(did)) return false end
  if did and F.UI and F.UI.QuickSync then pcall(F.UI.QuickSync, true) end
  return did
end

---------------------------------------------------------------------------------------------------------------------
-- What vendor flips have made: bought (units, paid), sold to vendors (units, what the vendor paid, what those had
-- cost), this session and in all. What's still held is kept per character, with what it cost.

local function Tally() return { bought = 0, paid = 0, sold = 0, got = 0, cost = 0 } end
S.flipSession = Tally()

function F.FlipBook()
  local d = DB() or {}
  d.flipBook = d.flipBook or { life = Tally(), held = {} }
  local b = d.flipBook
  b.life = b.life or Tally()
  b.held = b.held or {}
  local me = MW.Me()
  b.held[me] = b.held[me] or {}
  return b, b.held[me]
end

function F.FlipNoteBuy(id, n, paid)
  if not (DB() and id and n and n > 0) then return end
  local b, held = F.FlipBook()
  local h = held[id] or { n = 0, paid = 0 }
  held[id] = h
  h.n, h.paid = h.n + n, h.paid + (paid or 0)
  for _, t in ipairs({ b.life, S.flipSession }) do t.bought, t.paid = t.bought + n, t.paid + (paid or 0) end
end

-- n of a held flip sold to a vendor for got: returns what that made over what they cost, how many of them were flips
-- and what those fetched (nil: not one of the flips). More sold than the book holds (some weren't bought as flips):
-- only the flips are booked, with their share of the gold. Until 6 Dec 2026 the whole sale's gold went against the
-- few flips left: All At Once sold 40 Shadow Silk in one go with 8 on the book, booked as "8 for 4g" (80s), making up
-- about 3g 19s of profit.
function F.FlipNoteSold(id, n, got)
  if not (DB() and id and n and n > 0) then return nil end
  local b, held = F.FlipBook()
  local h = held[id]
  if not (h and h.n > 0) then return nil end
  if n > h.n then got, n = got * h.n / n, h.n end
  local cost = h.paid * n / h.n
  h.n, h.paid = h.n - n, h.paid - cost
  if h.n <= 0 then held[id] = nil end
  for _, t in ipairs({ b.life, S.flipSession }) do t.sold, t.got, t.cost = t.sold + n, t.got + got, t.cost + cost end
  Log("flip: sold %d x %d to a vendor for %s (cost %s)", n, id, Money(got), Money(cost))
  -- in Your sales too, with what they cost: what you buy that comes straight to your bags sends no mail to take it from
  -- (a name not known yet is left to Your sales to find: "Item 1234" is never saved as one)
  local name = F.ItemName(id)
  if name == "Item " .. id then name = nil end
  if MW.Inventory and MW.Inventory.NoteVendorSale then pcall(MW.Inventory.NoteVendorSale, id, n, got, name, cost) end
  return got - cost, n, got
end

-- Held flips that left this character away from a vendor (mailed, crafted with, posted, destroyed) come off the book.
-- Until 11 Dec 2026 only a vendor's gold took them off, so 20 Runecloth bought as a flip and mailed away stayed "held"
-- for good, and the next 20 you farmed were offered as "Sell 20 vendor flips". Counted in bags and bank together (a
-- trip to the bank is not a loss), and only a fall seen this session counts: gear still in the mail has not been in
-- your bags yet, so it stays. Your own of the same item are used up first: no more comes off than leaves fewer in
-- hand than the book holds. At a vendor the sale is judged first (Judge); what it didn't book is taken off on closing.
function F.Have(id) return C_Item and C_Item.GetItemCount and C_Item.GetItemCount(id, true) or 0 end
function F.FlipHeldCheck()
  if not DB() or S.merchant then return end
  local _, held = F.FlipBook()
  local was, seen = S.heldSeen or {}, {}
  for id, h in pairs(held) do
    local have = F.Have(id)
    seen[id] = have
    if was[id] and have < was[id] and h.n > have then
      local gone = math.min(was[id] - have, h.n - have)
      Log("flip book: %d x %d left your bags, not at a vendor: %d still held", gone, id, h.n - gone)
      h.paid, h.n = h.paid * (h.n - gone) / h.n, h.n - gone
      if h.n <= 0 then held[id] = nil end
      F.Changed()
    end
  end
  S.heldSeen = seen
end

-- Once a login, a little after it (bags loaded): each stackable's held count cut to what this character has in bags,
-- bank and mail (MW.Inventory.Has, as MW.Fold counts). Clears flips stuck on the book from before 11 Dec 2026, when
-- mailing them away didn't take them off. Gear is left alone: it can wait in the mail since your last visit, and the
-- mail is only known as last read. The owner's pick, 11 Dec 2026. Wrong only ever loses a booking, never sells yours.
F.HELD_CAP_AFTER = 10
function F.FlipHeldCap()
  if not (DB() and MW.Inventory and MW.Inventory.Has) then return end
  -- at a vendor: a sale may be on its way to being judged (F.FlipWatch), so after it
  if S.merchant then C_Timer.After(F.HELD_CAP_AFTER, function() pcall(F.FlipHeldCap) end) return end
  local _, held = F.FlipBook()
  local cut = false
  for id, h in pairs(held) do
    local stack = F.StackSize(id)
    if stack and stack > 1 and (h.n or 0) > 0 then
      local bags, bank, mail = MW.Inventory.Has(id)
      local have = (bags or 0) + (bank or 0) + (mail or 0)
      if h.n > have then
        Log("flip book: %s, %d held at login, the rest gone", F.ItemName(id), have)
        if have <= 0 then held[id] = nil
        else h.paid, h.n = h.paid * have / h.n, have end
        cut = true
      end
    end
  end
  if cut then F.Changed() end
end

-- What a tally has made: vendors' money for what was sold, less what those cost.
function F.FlipMade(t) return (t.got or 0) - (t.cost or 0) end

-- Held flips in your bags: { { bag, slot, id, n, value } }, units, what a vendor pays, what they cost. Only whole
-- stacks, and no more of an item than the flips bought (your own of the same item stay).
function F.FlipSellable()
  local _, held = F.FlipBook()
  local left, out, units, value, cost = {}, {}, 0, 0, 0
  for id, h in pairs(held) do left[id] = h.n end
  if not next(left) then return out, 0, 0, 0 end
  for bag = 0, NUM_BAG_SLOTS or 4 do
    for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
      local info = C_Container.GetContainerItemInfo(bag, slot)
      local id = info and info.itemID
      local n = info and (info.stackCount or 1) or 0
      if id and (left[id] or 0) >= n and n > 0 and not info.isLocked then
        local sell = F.SellPrice(id) or 0
        if sell > 0 then
          left[id] = left[id] - n
          out[#out + 1] = { bag = bag, slot = slot, id = id, n = n, value = sell * n }
          units, value = units + n, value + sell * n
          local h = held[id]
          cost = cost + h.paid / h.n * n
        end
      end
    end
  end
  return out, units, value, cost
end

-- At a vendor holding flips: one press sells them. { label, sub, run }, or nil.
function F.FlipSellAction()
  if not (S.merchant and DB() and MW.On()) or S.selling then return nil end
  local list, units, value, cost = F.FlipSellable()
  if units == 0 then return nil end
  return { kind = "primary", label = "Sell " .. units .. " vendor flips",
           sub = "For " .. Money(value) .. ": " .. OverCost(value - cost),
           run = function()
             local l = F.FlipSellable()
             if #l == 0 then return end
             S.selling = { queue = l, total = #l, done = 0, value = 0, items = 0 }
             F.Changed()
           end }
end

-- Selling them, a few a moment.
function F.PumpSelling()
  local s = S.selling
  if not s then return end
  if not S.merchant then S.selling = nil F.Msg("The vendor closed.", "bad") return end
  for _ = 1, 6 do
    local e = table.remove(s.queue, 1)
    if not e then
      S.selling = nil
      F.Msg("Sold " .. s.items .. " vendor flips for " .. Money(s.value) .. ".", "good")
      return
    end
    local info = C_Container.GetContainerItemInfo(e.bag, e.slot)
    if info and info.itemID == e.id and not info.isLocked then
      C_Container.UseContainerItem(e.bag, e.slot)
      s.value, s.items = s.value + e.value, s.items + e.n
    end
    s.done = s.done + 1
  end
  F.Changed()
end

-- Sold at a vendor, by any means (the Sell button, a right-click, another add-on): what left your bags while the
-- vendor's open, and the gold that came in, judged together once both have been still a moment (F.WATCH_SETTLE).
-- Everything in your bags is counted, not only the flips: on 5 Dec 2026 17 Bottled Screams went in a burst of about 150
-- stacks, the junk's gold covered for them, and a vendor paying a fifth of what was said was never noticed.
F.WATCH_SETTLE = 1.5
local watch
local function BagCounts(held)
  local n = {}
  if C_Container and C_Container.GetContainerNumSlots then
    for bag = 0, NUM_BAG_SLOTS or 4 do
      for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
        local info = C_Container.GetContainerItemInfo(bag, slot)
        if info and info.itemID then n[info.itemID] = (n[info.itemID] or 0) + (info.stackCount or 1) end
      end
    end
  end
  for id in pairs(held) do n[id] = F.Count(id) end
  return n
end
-- What a vendor is said to pay for one: the flips' figure for what could be a flip, else the game's own.
local function Said(id, held)
  local d = DB()
  if held[id] or (d and d.sellPrices and d.sellPrices[id]) then return F.SellPrice(id) end
  return C_Item and C_Item.GetItemInfo and select(11, C_Item.GetItemInfo(id)) or nil
end
function F.FlipWatchStart()
  local _, held = F.FlipBook()
  watch = { money = GetMoney(), n = BagCounts(held) }
end
-- A repair at the vendor takes gold for nothing that left the bags: whatever's being judged then isn't judged, and
-- nor is what sells in the next moment (a repair first, by you or an add-on, used to open the batch unmarked: its 5s
-- read as 20 Linen Cloth paying 75c each, kept for good). A repair the guild pays for moves no gold of yours, so the
-- hook marks it too.
if hooksecurefunc then
  pcall(hooksecurefunc, "RepairAllItems", function()
    if not watch then return end
    watch.batch = watch.batch or { gone = {}, gained = 0, at = GetTime() }
    watch.batch.mixed = true
  end)
end
function F.FlipWatch()
  if not (watch and S.merchant) then return end
  local _, held = F.FlipBook()
  local now = BagCounts(held)
  local money = GetMoney()
  local b = watch.batch or { gone = {}, gained = 0 }
  local moved = money ~= watch.money
  -- gold only comes in from a sale: gold going out (a repair of any kind, something bought) is not a vendor paying
  -- less, so it isn't taken off what the sale paid, and the batch isn't judged
  if money > watch.money then b.gained = b.gained + money - watch.money
  elseif money < watch.money then b.mixed = true end
  watch.money = money
  for id, before in pairs(watch.n) do
    local n = now[id] or 0
    if n < before then b.gone[id] = (b.gone[id] or 0) + before - n moved = true
    elseif n > before then b.mixed, moved = true, true end   -- bought or bought back: the gold isn't only sales
  end
  for id in pairs(now) do if not watch.n[id] then b.mixed, moved = true, true end end
  watch.n = now
  if moved then b.at = GetTime() watch.batch = b end
end

-- A sale, judged once it's still: one item that came up short is believed at what it paid; several that came up short
-- are none of them flips until one sells in full; held flips are booked at the gold that came in.
local function Judge(b)
  local d = DB()
  if not (d and next(b.gone)) then return end
  local _, held = F.FlipBook()
  local expect, flips, kinds, only, unknown = 0, {}, 0, nil, false
  local gained = b.gained
  for id in pairs(b.gone) do kinds, only = kinds + 1, id end
  -- The way back from a wrong lesson, when one kind sold by itself and nothing else moved the gold:
  --   an item kept as one vendors refuse (F.NoVendor) that a vendor has now paid for is back at its price;
  --   a lower price a vendor was once seen to pay (vendorPaid) is dropped once a vendor pays the game's figure in full.
  -- Neither was ever undone until 11 Dec 2026.
  if kinds == 1 and not b.mixed and gained > 0 then
    if d.noVendor and d.noVendor[only] and not F.NO_VENDOR[only] then
      d.noVendor[only] = nil
      if d.sellPrices then d.sellPrices[only] = nil end
      fresh[only] = nil
      Log("a vendor paid for %s: no longer kept as not sold to vendors", F.ItemName(only))
      local say = F.ItemName(only) .. ": a vendor bought it. Back on vendor flips."
      F.Msg(say, "good")
      F.Say(say)
      S.flips = nil
    end
    local paid, known = d.vendorPaid and d.vendorPaid[only], d.sellPrices and d.sellPrices[only]
    if paid and known and known > paid and F.SellFresh(only) and gained >= b.gone[only] * known * 0.98 then
      d.vendorPaid[only] = nil
      Log("vendor paid %s for %s again, not %s", Money(known), F.ItemName(only), Money(paid))
      local say = F.ItemName(only) .. ": the vendor paid " .. Money(known) .. " each. Flips use " .. Money(known) .. " again."
      F.Msg(say, "good")
      F.Say(say)
      S.flips = nil
    end
  end
  for id, n in pairs(b.gone) do
    local sell = Said(id, held)
    if not sell then unknown = true sell = 0 end
    flips[id] = { n = n, sell = sell }
    expect = expect + n * sell
  end
  local judged = not (b.mixed or unknown) and expect > 0 and gained > 0
  if judged and gained < expect * 0.9 then
    if kinds == 1 and (held[only] or (d.sellPrices and d.sellPrices[only])) then
      local g = flips[only]
      local each = math.floor(gained / g.n)
      d.vendorPaid = d.vendorPaid or {}
      d.vendorPaid[only] = each
      local say = F.ItemName(only) .. ": the vendor paid " .. Money(each) .. " each, not " .. Money(g.sell) .. ". Flips use " .. Money(each) .. " now."
      Log("vendor paid %s for %s, not %s", Money(each), F.ItemName(only), Money(g.sell))
      F.Msg(say, "bad")
      F.Say(say)
      S.flips = nil
    elseif kinds > 1 then
      -- which paid less isn't known: what could be a flip waits until it sells in full
      local names = {}
      d.vendorDoubt = d.vendorDoubt or {}
      for id in pairs(flips) do
        if held[id] or (d.sellPrices and d.sellPrices[id]) then
          d.vendorDoubt[id] = GetServerTime()
          names[#names + 1] = F.ItemName(id)
        end
      end
      table.sort(names)
      Log("vendor short: paid %s for what was said to pay %s, %d kinds", Money(gained), Money(expect), kinds)
      if #names > 0 then
        local list = #names > 4 and (table.concat(names, ", ", 1, 4) .. " and " .. (#names - 4) .. " more") or table.concat(names, ", ")
        local say = "A vendor paid " .. Money(gained) .. " for what was said to pay " .. Money(expect) .. ". Not flips until they sell in full: " .. list .. "."
        F.Msg(say, "bad")
        F.Say(say)
        S.flips = nil
      end
    end
  elseif judged and gained >= expect * 0.98 and d.vendorDoubt then
    for id in pairs(flips) do
      if d.vendorDoubt[id] then
        d.vendorDoubt[id] = nil
        Log("vendor paid in full for %s: no longer in doubt", F.ItemName(id))
        S.flips = nil
      end
    end
  end
  -- held flips sold: booked at the gold that came in, shared by what each was said to pay, never more than said. Gold
  -- under half of it: not sold to the vendor (mailed, banked, destroyed), so not booked. But one kind gone by itself
  -- with gold in is a sale however little it paid (the Bottled Screams at a fifth): booked, as the loss it was. Left
  -- unbooked it stayed on the book for good.
  if expect > 0 and (gained >= expect * 0.5 or (judged and kinds == 1)) then
    local share = math.min(1, gained / expect)
    local made, units, got = 0, 0, 0
    for id, g in pairs(flips) do
      if held[id] then
        local m, bn, bgot = F.FlipNoteSold(id, g.n, math.floor(g.n * g.sell * share + 0.5))
        if m then made, units, got = made + m, units + bn, got + bgot end   -- what was flips: the rest isn't the book's
      end
    end
    S.flipSold = S.flipSold or { units = 0, got = 0, made = 0 }
    S.flipSold.units, S.flipSold.got, S.flipSold.made = S.flipSold.units + units, S.flipSold.got + got, S.flipSold.made + made
  elseif expect == 0 then
    for id in pairs(flips) do if held[id] then F.Msg(F.ItemName(id) .. ": a vendor pays nothing for it.", "bad") end end
  end
  F.Changed()
end
-- force: the vendor's closing, judge what's there now.
function F.FlipWatchSettle(force)
  local b = watch and watch.batch
  if not b or not (force or GetTime() - b.at >= F.WATCH_SETTLE) then return end
  watch.batch = nil
  Judge(b)
end

-- A vendor closed: what was sold there, said once.
function F.FlipWatchEnd()
  F.FlipWatch()
  F.FlipWatchSettle(true)
  watch = nil
  local sd = S.flipSold
  S.flipSold = nil
  if sd and sd.units > 0 then
    F.Say("vendor flips: sold " .. sd.units .. " for " .. Money(sd.got) .. ", " .. OverCost(sd.made)
      .. ". This session " .. Signed(F.FlipMade(S.flipSession)) .. ", in all "
      .. Signed(F.FlipMade(F.FlipBook().life)) .. ".")
  end
end

-- What flips have made, in a line: this session's and all of it, and what's still held to sell.
function F.FlipBookText()
  local b, held = F.FlipBook()
  local hn, hp = 0, 0
  for _, h in pairs(held) do hn, hp = hn + h.n, hp + h.paid end
  local ses, life = S.flipSession, b.life
  local parts = { "this session " .. Signed(F.FlipMade(ses)) .. " (" .. ses.sold .. " sold)",
                  "in all " .. Signed(F.FlipMade(life)) .. " (" .. life.sold .. " sold for " .. Money(life.got) .. ")" }
  if hn > 0 then parts[#parts + 1] = hn .. " bought and not sold yet (" .. Money(hp) .. ")" end
  return "made " .. table.concat(parts, "; ")
end

---------------------------------------------------------------------------------------------------------------------
-- /mw flips

function F.SetOn(on)
  local d = DB()
  if not d then return end
  d.on = on and true or false
  if not on then F.Stop() end
  S.flips, S.watch = nil, nil
  F.Changed()
end

-- Everything under way stops (flips turned off, Marketwright turned off, the house closed).
function F.Stop()
  F.CancelPurchase()
  S.checking, S.flipBuy, S.flipWant, S.flipRun, S.flipReady, S.watch, S.flipHot = nil, nil, nil, nil, nil, nil, nil
  S.flipMiss, S.flipLow = nil, nil
  local A = MW.AH
  if A and A.Sweeping and A.Sweeping() and A.SweepEnd then pcall(A.SweepEnd, false) end
  F.Changed()
end

function F.SayFlips()
  local d = DB()
  if not d then return end
  -- at the auction house: the list beside it comes back if you closed it
  if AHOpen() and S.panelClosed then S.panelClosed = nil F.Changed() end
  local b = F.FlipBook()
  if b.life.bought > 0 then F.Say("vendor flips " .. F.FlipBookText() .. ".") end
  if not d.on then F.Say("vendor flips are off. /mw flips on, or in /mw.") return end
  if not F.FlipsOn() then F.Say("vendor flips: both minimums are off. Set one in /mw.") return end
  F.FindFlips(function(fl)
    if fl.missing then F.Say("vendor flips come from Marketwright's scans, and there are none saved yet.") return end
    local from = fl.scanAt and (" (your scan " .. F.Ago(fl.scanAt) .. ")") or ""
    local later = fl.unknown > 0 and (" " .. (fl.unknown == 1 and "1 item's vendor price isn't" or (fl.unknown .. " items' vendor prices aren't"))
      .. " loaded yet: /mw flips again in a few seconds.") or ""
    if fl.count == 0 then
      F.Say("nothing on the auction house under what a vendor pays by enough (" .. F.FlipFloorText() .. ")" .. from .. "." .. later)
      return
    end
    F.Say(fl.count .. (fl.count == 1 and " item" or " items") .. " listed under what a vendor pays, " .. Signed(fl.total)
      .. " in all" .. from .. ":")
    for i = 1, math.min(10, #fl.rows) do
      local r = fl.rows[i]
      local name = F.ItemName(r.id)
      if r.done then
        F.Say("  " .. name .. ": bought " .. (r.got or 0) .. ".")
      elseif r.n then
        F.Say("  " .. name .. ": " .. r.n .. " for " .. Money(r.cost) .. ", a vendor pays " .. Money(r.sell * r.n)
          .. " (" .. Signed(r.profit) .. ")")
      else
        F.Say("  " .. name .. ": from " .. Money(r.low) .. " each, a vendor pays " .. Money(r.sell) .. " ("
          .. Signed(r.profit) .. " each)")
      end
    end
    F.Say((fl.count > 10 and (fl.count - 10 .. " more. ") or "") .. "At the auction house, the flip list beside it buys them." .. later)
  end)
end

-- /mw flips, /mw flips on, /mw flips off
function F.Slash(msg)
  local arg = strtrim(((msg or ""):gsub("^flips?", "")))   -- gsub's count, passed on, is what strtrim would trim
  if not DB() then return end
  if arg == "on" or arg == "off" then
    F.SetOn(arg == "on")
    F.Say("vendor flips: " .. (arg == "on" and ("on (" .. F.FlipFloorText() .. ")") or "off"))
    return
  end
  F.SayFlips()
end

---------------------------------------------------------------------------------------------------------------------
-- Carried over from Craftwright, once (6 Dec 2026: "we would scrape the setting for flipping out of CW if it's all in
-- MW, so just copy mine as defaults"). Craftwright had flips on whenever either minimum was set. Its keys are left
-- where they were; Craftwright no longer reads them.

F.CARRY = { "flipMin", "flipMinGear", "flipSound", "flipSoundKit", "flipBook", "flipSeen", "noVendor", "sellPrices",
            "stackSizes", "startByClick", "confirmByClick" }

local function Copy(v)
  if type(v) ~= "table" then return v end
  local out = {}
  for k, x in pairs(v) do out[k] = Copy(x) end
  return out
end

function F.CarryOver(d)
  local cw = rawget(_G, "CraftwrightDB")
  if d.flipsCarried or d.flips ~= nil or type(cw) ~= "table" then return false end
  local any = false
  for _, k in ipairs(F.CARRY) do if cw[k] ~= nil then any = true end end
  if not any then return false end
  local f = {}
  for _, k in ipairs(F.CARRY) do if cw[k] ~= nil then f[k] = Copy(cw[k]) end end
  -- flips that were off before gear had a minimum of its own (Craftwright 0.8.10) stay off
  if f.flipMinGear == nil and f.flipMin == false then f.flipMinGear = false end
  f.on = (f.flipMin or f.flipMinGear) and true or false
  d.flips = f
  d.flipsCarried = I.Now()
  Log("vendor flips carried over from Craftwright: %s", f.on and "on" or "off")
  return true
end

function F.Init()
  local d = I.DB()
  if not d then return end
  local carried = F.CarryOver(d)
  d.flips = d.flips or {}
  d.flipsCarried = d.flipsCarried or I.Now()   -- looked once: never again
  for k, v in pairs(F.DEFAULTS) do if d.flips[k] == nil then d.flips[k] = v end end
  F.ready = true
  if carried then
    C_Timer.After(10, function()
      F.Say("vendor flips are in Marketwright now, with your Craftwright settings: " .. (F.On() and "on" or "off")
        .. ", " .. F.FlipFloorText() .. ". /mw flips.")
    end)
  end
end

---------------------------------------------------------------------------------------------------------------------
-- Events

local ev = CreateFrame("Frame")
local handlers = {}
local function On(event, fn) handlers[event] = fn ev:RegisterEvent(event) end
ev:SetScript("OnEvent", function(_, event, ...)
  local fn = handlers[event]
  if not fn then return end
  if event ~= "PLAYER_LOGIN" and not F.ready then return end
  local ok, err = pcall(fn, ...)
  if not ok then Log("flips %s error: %s", event, tostring(err)) if MW.Caught then MW.Caught(err, "flips " .. event) end end
end)

-- A search's answer: the order book (what a stack's price is asked against), and a check's or the watch's answer.
local function Answer(kind, id, ls, full)
  local chk = S.checking
  local flip = chk and chk.id == id and chk.flip
  if flip then S.checking = nil end
  if not full and #ls == 0 then
    -- no answer came: not a "none listed"
    if flip then F.Msg("No answer from the auction house. Click again.", "bad") end
    F.Changed()
    return
  end
  S.books[id] = { t = Now(), list = ls, commodity = kind == "commodity" }
  if full and MW.Resell then
    local ok, err = pcall(MW.Resell.Found, id, ls, kind)
    if not ok then Log("resell: %s", tostring(err)) end
  end
  if not (F.On() or ResellOn()) then return end
  if flip then
    F.FlipLive(flip, kind, ls, chk.go)
    if chk.waited and flip.live then F.FlipPing(flip) end
  end
  if full then F.FlipWatched(id, ls, kind) end
  F.Changed()
end

local function Bought(auctionID) if F.FlipBought(auctionID) then F.Changed() end end

On("PLAYER_LOGIN", function()
  F.Init()
  C_Timer.After(F.HELD_CAP_AFTER, function() pcall(F.FlipHeldCap) end)
  local A = MW.AH
  if A and A.OnResults then A.OnResults(function(...) if F.ready then Answer(...) end end) end
  if A and A.OnBought then A.OnBought(function(id) if F.ready then Bought(id) end end) end
  if MW.OnLook then
    MW.OnLook(function(ids, kind)
      if kind ~= "browse" or not F.ready then return end
      -- you browsing the house's list (not a sweep of ours): our searches wait a few seconds
      if not (A and A.Sweeping and A.Sweeping()) then F.BgQuiet(4, "you browsing the auction house") end
      F.FlipLooked(ids)
    end, "flips")
  end
  if MW.OnMarket then MW.OnMarket(function() S.books, S.flips, S.watch = {}, nil, nil end) end
end)

On("AUCTION_HOUSE_SHOW", function() S.panelClosed = nil F.Changed() end)
On("AUCTION_HOUSE_CLOSED", function()
  F.CancelPurchase()
  S.checking, S.flipBuy, S.flipReady, S.flips, S.flipRun, S.watch = nil, nil, nil, nil, nil, nil
  S.flipAuto, S.flipWant, S.flipHeard, S.flipHot, S.panelClosed = nil, nil, nil, nil, nil
  S.flipMiss, S.flipLow = nil, nil
  if MW.Resell then MW.Resell.Clear() end
  F.Changed()
end)

-- A row whose check turned out wrong at the price (some sold since): not ready, and checked again by itself straight
-- away rather than at the next press. The owner, 6 Dec 2026: when it's busy "it has to be told to manually buy, check,
-- buy, check". True: it's checked again by itself (flips are on, so the background checks run).
local function Recheck(row)
  row.live = nil
  row.noDirect = true   -- what was seen is wrong now: the next press checks
  if S.flipAuto then S.flipAuto[row.id] = nil end
  return row.kind ~= "resell" and F.FlipsOn()   -- a resell isn't checked by itself: a press checks it
end

On("COMMODITY_PRICE_UPDATED", function(unit, total)
  local q = S.quote
  if not (q and not q.total and not q.confirmed) then return end
  q.unit, q.total, q.readyAt = unit, total, GetTime() + 0.35
  Log("flip quote in: %s total", Money(total))
  -- bought only at what the check found (or less), so every unit is one a vendor pays more for. Any dearer (some sold
  -- since, and the game fills the rest from listings above them) and it isn't bought.
  local fl = q.flip
  local dear = fl and (total >= fl.worth or total > fl.expect)
  -- a resell: a little dearer than its search found is still bought, while it makes your least. The owner, 8 Dec
  -- 2026, on refusing 1c over: "if it went up by like 1c is it a big deal for this? i question it"
  if fl and fl.resell then dear = fl.worth - total < (fl.least or 0) end
  if dear then
    local again = Recheck(fl.row)
    Log("flip: %d x %d quoted %s (checked at %s, a vendor pays %s): not bought", q.n, q.id, Money(total),
      Money(fl.expect), Money(fl.worth))
    F.CancelPurchase(fl.resell and ("Dearer now: makes under " .. Money(fl.least or 0) .. ". Not bought.")
      or total >= fl.worth and "Dearer now than a vendor pays. Not bought."
      or (fl.direct and "Not worth it at today's prices. Press to check." or (again
      and "Some sold since the check. Checking again." or "Some sold since the check. Click to check again.")))
    F.Changed()
    return
  end
  local d = DB()
  -- a resell is paid by a click, never by itself: it's gold put up on a price, not one a vendor pays for sure
  if not (d and d.confirmByClick) and not (fl and fl.resell) then
    q.auto = true
    C_Timer.After(0.4, function()
      if S.quote == q and not q.confirmed then
        q.auto = nil
        F.ConfirmPurchase()
      end
    end)
  end
  F.Changed()
end)

On("COMMODITY_PRICE_UNAVAILABLE", function()
  local q = S.quote
  if not (q and not q.confirmed) then return end
  if q.flip then   -- fewer listed than the check found: check again
    local again = Recheck(q.flip.row)
    S.quote = nil
    F.Msg(again and "Fewer listed than the check found. Checking again."
      or "Fewer listed than the check found. Click to check again.", "bad")
    return
  end
  S.quote = nil
  F.Msg("No price came back. Press again.", "bad")
end)

On("COMMODITY_PURCHASE_SUCCEEDED", function()
  local q = S.quote
  if not (q and q.confirmed) then return end
  S.quote = nil
  local b = S.books[q.id]
  if b then  -- what we bought is gone from the book
    local left = q.n
    for _, l in ipairs(b.list) do
      local take = math.min(left, l.qty)
      l.qty, left = l.qty - take, left - take
      if left <= 0 then break end
    end
  end
  local fl = q.flip
  if not fl then return end
  local row = fl.row
  row.got, row.spent = (row.got or 0) + q.n, (row.spent or 0) + q.total
  row.inBags = true   -- a stack bought this way comes straight to your bags, not by mail (the row's tooltip says so)
  if fl.resell then MW.Resell.Bought(row, q.n, q.total) else F.FlipNoteBuy(q.id, q.n, q.total) end
  local where = fl.resell and row.plan and (" to relist at " .. Money(row.plan.relist)) or " at a vendor"
  Log("flip: bought %d x %d for %s", q.n, q.id, Money(q.total))
  local left = (fl.all or q.n) - q.n
  if fl.part and left > 0 then
    -- what your gold paid for: the rest stays on the list, checked again on the next press
    row.n, row.cost = left, math.max(0, (fl.allCost or q.total) - fl.expect)
    row.profit, row.live = row.sell * row.n - row.cost, nil
    F.Msg("Bought " .. q.n .. " " .. F.ItemName(q.id) .. ": " .. Signed(fl.worth - q.total) .. ". " .. left .. " left", "good")
    return
  end
  row.n, row.cost, row.profit = 0, 0, 0
  row.done, row.doneAt, row.live = true, Now(), nil
  if S.flipReady == row or not S.flipReady then S.flipReady = F.FlipBestReady() end
  F.Msg("Bought " .. q.n .. " " .. F.ItemName(q.id) .. ": " .. Signed(fl.worth - q.total) .. where, "good")
end)

On("COMMODITY_PURCHASE_FAILED", function()
  if S.quote and S.quote.confirmed then S.quote = nil F.Msg("That purchase failed. Press to try again.", "bad") end
end)

-- "Interface action failed because of an AddOn": the game wants a press for the price, or to pay. Only while a flip's
-- price is out: Craftwright's own buys have their own. Or for a bid on gear (PlaceBid) while one of ours is out: a
-- waiting press bids from the timer when the house frees (F.PumpFlipWant), and a bid turned away used to sit 10
-- seconds as "Buying", then throw the check away. Now it's put back at once and kept (bidByClick), so the timer
-- doesn't bid again.
local function Blocked(addon, fn)
  local d = DB()
  local fb = S.flipBuy
  if fb and d and tostring(fn):find("PlaceBid") then
    Log("BLOCKED: %s called %s", tostring(addon), tostring(fn))
    d.bidByClick = true
    local a = fb.a
    if a then a.bids = math.max(0, (a.bids or 1) - 1) end
    fb.n = (fb.n or 1) - 1
    if fb.n <= 0 then S.flipBuy = nil end
    if F.FlipIsReady(fb.row) then S.flipReady = fb.row end
    F.Msg("The game wants a click to buy. Click Buy.", "warn")
    return
  end
  local q = S.quote
  if not q then return end
  if tostring(fn):find("StartCommoditiesPurchase") and not q.total then
    Log("BLOCKED: %s called %s", tostring(addon), tostring(fn))
    d.startByClick = true
    S.quote = nil
    if q.flip then S.flipReady = q.flip.row end
    F.Msg("The game wants a click for the price. Click Buy.", "warn")
  elseif tostring(fn):find("ConfirmCommoditiesPurchase") and q.confirmed then
    Log("BLOCKED: %s called %s", tostring(addon), tostring(fn))
    d.confirmByClick = true
    q.confirmed, q.auto = nil, nil
    F.Msg("The game wants a click to pay. Click Buy.", "warn")
  end
end
On("ADDON_ACTION_BLOCKED", Blocked)
On("ADDON_ACTION_FORBIDDEN", Blocked)

On("MERCHANT_SHOW", function() pcall(F.FlipHeldCheck) S.merchant = true pcall(F.FlipWatchStart) F.Changed() end)
On("MERCHANT_CLOSED", function()
  pcall(F.FlipWatchEnd)
  S.merchant = false
  S.selling = nil
  pcall(F.FlipHeldCheck)
  F.Changed()
end)
On("BAG_UPDATE_DELAYED", function()
  if S.merchant then pcall(F.FlipWatch) F.Changed() elseif F.ready then pcall(F.FlipHeldCheck) end
end)
On("PLAYER_MONEY", function() if S.merchant then pcall(F.FlipWatch) end end)
On("GET_ITEM_INFO_RECEIVED", function(id)
  F.SellArrived(id)
  if id and F.pending[id] then F.pending[id] = nil F.Changed() end
end)

-- "The merchant doesn't want that item": what was just sold from your bags isn't bought by vendors. "You're doing that
-- too fast" at the auction house: our searches stop for a bit, so yours goes through.
On("UI_ERROR_MESSAGE", function(_, msg)
  if type(msg) ~= "string" then return end
  local low = msg:lower()
  if S.merchant and (msg == (ERR_VENDOR_DOESNT_BUY or "") or low:find("want that item", 1, true)) then
    -- only when one kind was used in the last 3 seconds: with two (a fast second right-click, a sell-all add-on, our
    -- own Sell button's six a moment) the refusal used to land on the last one used, a perfectly good item marked
    -- for good. Which of several it was isn't known, so nothing is learned: it's refused again when sold alone.
    local id
    for _, u in ipairs(S.uses or {}) do
      if GetTime() - u.t < 3 then
        if id and id ~= u.id then id = false break end
        id = u.id
      end
    end
    if id then F.NoVendor(id) end
  end
  if AHOpen() and low:find("too fast", 1, true) then
    F.BgQuiet(10, "the game said too fast")
    local A = MW.AH
    if A and A.Sweeping and A.Sweeping() and A.SweepEnd then A.SweepEnd(false) end
    Log("auction house: too fast, flip searches wait 10 s")
  end
end)

-- Something used from your bags at a vendor (a right-click, the Sell button, another add-on): what, kept a moment, so
-- a vendor refusing it knows which item it was (S.uses: the last 3 seconds' worth).
if hooksecurefunc and C_Container and C_Container.UseContainerItem then
  pcall(hooksecurefunc, C_Container, "UseContainerItem", function(bag, slot)
    if not S.merchant then return end
    local info = C_Container.GetContainerItemInfo(bag, slot)
    if not (info and info.itemID) then return end
    local uses, now = S.uses or {}, GetTime()
    S.uses = uses
    while uses[1] and now - uses[1].t >= 3 do table.remove(uses, 1) end
    uses[#uses + 1] = { id = info.itemID, t = now }
  end)
end

-- Timeouts, the watch, the waiting press and the selling, five times a second. Nothing but the vendor prices with
-- flips off.
C_Timer.NewTicker(0.2, function()
  if not (F.ready and MW.On()) then return end
  local ok, err = pcall(function()
    F.PumpSellPrices()
    F.PumpScanVendor()
    F.PumpSelling()
    F.FlipWatchSettle()
    if not AHOpen() then return end
    local now = GetTime()
    local q = S.quote
    if q then
      if not q.total and now - q.at > 6 then F.CancelPurchase("No price came back. Press again.")
      elseif q.confirmed and now - q.at > 10 then S.quote = nil F.Msg("No answer from the auction house. Check your bags.", "bad")
      elseif q.total and not q.confirmed and now - q.at > 30 then F.CancelPurchase() F.Changed() end
    end
    if S.checking and now - S.checking.at > 10 then S.checking = nil F.Changed() end
    local fb = S.flipBuy
    if fb and now - fb.at > 10 then
      S.flipBuy, fb.row.live = nil, nil
      F.Msg("No answer from the auction house. Click to check again.", "bad")
    end
    F.PumpFlipWant()
    F.PumpFlipWatch()
  end)
  if not ok then Log("flips: %s", tostring(err)) end
  if S.msg and GetTime() > S.msg.untilT then S.msg = nil F.Changed() end
end)
