-- Measuring sales at the auction house: while it's open and you're not using it, a few items are searched in turn,
-- each about every 5 minutes. A search sees every listing, so between two it sees what sold; full scans 15 minutes
-- apart miss whatever is listed and bought in between, which on 6 Dec 2026 was most of it (Thick Spider's Silk: the
-- searches saw 544 sold in 134 minutes, the full scans 90). The collector's copy records them for the Forge
-- (MW.Record); a guildmate's copy keeps what it measured and sends it to the collector (MW.Guild).
--
-- Which items: what Craftwright asks for (its best crafts and their materials), then what you've sold lately, then
-- cloth, the most listed first. The owner, 6 Dec 2026: "it should able to be disabled obviously but i want to keep
-- data flowing if there is no noticeable (at all) impact". So it searches only when nothing else is waiting: not
-- within 2 minutes of your own search or browse (AH.UserQuiet), not while you sell, not while a search is out.
--
--   Marketwright.Demand.On()              measuring is on (MarketwrightDB.measure ~= false; /mw measure)
--   Marketwright.Demand.Want(source, ids) ids to measure first, e.g. Craftwright's crafts; nil clears them
--   Marketwright.Demand.List()            what's measured, in order
--   Marketwright.Demand.Pump()            one step (a ticker calls it each second)
--
-- Jumps. A sweep sees every item's lowest price and how many are up about once a minute, and no more than that: it
-- can't tell units bought from units their seller moved to a higher price (8 Dec 2026, Silk Cloth: 1,219 left the
-- bottom at 2s02c to 2s05c and 1,219 came up at 2s09c; nobody bought them). So when a sweep shows an item's count
-- well down or its lowest price up, that item is searched then and there, ahead of the rotation, and once more a
-- couple of minutes on: a search shows how many are at each price and who sells them. The owner, 8 Dec 2026: "like
-- this would be automated to search that item then and there? and build it".
--   Marketwright.Demand.Jumps()           what's waiting for its search: { { id, worth, at, follow }, ... }, next first
--
-- The watch list. What's sold one at a time (gear, recipes, Darkmoon decks) gets no figure worth having from full
-- scans: on 8 Dec 2026 Lionheart Helm read 112 sold a day, when of 73 that left between scans 66 came back a few gold
-- cheaper, their sellers undercutting each other. A search shows who sells each one, so a seller relisting lower is
-- seen as that and not as a sale. The owner, 8 Dec 2026: "end game stuff like BIS and pre-BIS stuff is definitely
-- worth looking at. trinkets like from the DMF". So up to D.GEAR_MAX of them are searched in turn, each about every
-- 20 minutes (they sell slowly), one search in five while the rotation has an item due: the ones you pinned first
-- (/mw watch <item>, MarketwrightDB.watch), then every one listed from 100g up, the most gold listed first.
--   Marketwright.Demand.Gear()            the watch list, in order
--   Marketwright.Demand.Pin(id, on)       pin or unpin (on nil: the other way); returns whether it's pinned now

local MW = Marketwright
local I = MW.I
local D = {}
MW.Demand = D

D.EVERY = 300        -- seconds between two searches of one item
D.GAP = 12           -- seconds between two of ours
D.MAX = 24           -- items in the rotation
D.SOLD_DAYS = 14     -- what you sold this lately is measured
D.LIST_AGAIN = 60    -- seconds before the list is worked out again
D.JUMP_DROP = 0.10   -- a sweep's count this share under the sweep before's is a jump ...
D.JUMP_UNITS = 5     -- ... when that's this many or more
D.JUMP_RISE = 0.03   -- or its lowest price this share over the sweep before's
--                      or any gone with the lowest price up at all: the cheapest left
D.JUMP_WORTH = 10000 -- copper: what left, at the lowest price before, has to be worth this (1g) to be searched
D.JUMP_FRESH = 180   -- seconds: two sweeps further apart than this aren't compared
D.JUMP_MAX = 8       -- jumps waiting at most, the most worth kept: half of them what stacks, half what's sold one
--                      at a time (gear), which take turns, so a 500g helm doesn't keep cloth from ever being searched
D.JUMP_KEEP = 90     -- seconds a jump waits for its search before it's too old to tell anything
D.JUMP_FOLLOW = 120  -- seconds after its search an item is searched once more
D.SWEEP_SHORT = 0.9  -- a sweep with under this share of the items the one before had stopped part way (as Record's)
D.SWEEP_SHORT_RUN = 3    -- unless the list shrank: the third short sweep running at about one size is its size now,
D.SWEEP_SHRINK_MIN = 0.5 -- as is one when the last whole sweep is too old to compare; never one under this share
D.GEAR_EVERY = 1200  -- seconds between two searches of one item on the watch list
D.GEAR_MAX = 20      -- items on the watch list (one search in D.GEAR_TURN, 12 seconds each: 20 in 20 minutes)
D.GEAR_LEAST = 1000000   -- copper: sold one at a time and listed from this up (100g), it's watched without a pin
D.GEAR_TURN = 5      -- one search in this many is the watch list's while the rotation has an item due

local wants = {}     -- [source] = { id, ... }
local lastAt = {}    -- [id] = GetTime() of the last full answer for it, anyone's search
local nextAt, cur, list, listAt = 0, nil, nil, nil
local sweepNow, sweepWas = nil, nil   -- this sweep's items so far and the last whole one's: { at, t, b = {}, q = {} }
local shortN, shortRun = nil, 0       -- the last short sweep's size, and how many short ones running ended near it
local jumps = {}                       -- [id] = { worth, at (GetTime), follow = true for the second search, due }
local jumpTurn = false                 -- the last search was a jump's: the rotation has the next turn if one is due
local gear, gearAt = nil, nil          -- the watch list, and when it was worked out
local sinceGear = 0                    -- the rotation's searches since the watch list's last

local function DB() return I.DB and I.DB() end

function D.On()
  local d = DB()
  return d ~= nil and d.measure ~= false
end

function D.Want(source, ids)
  wants[source] = type(ids) == "table" and ids or nil
  list, gear = nil, nil
end

-- what you pinned to be watched: { [id] = true }
function D.Pinned()
  local d = DB()
  return d and type(d.watch) == "table" and d.watch or {}
end

function D.Pin(id, on)
  local d = DB()
  id = tonumber(id)
  if not (d and id) then return nil end
  if type(d.watch) ~= "table" then d.watch = {} end
  if on == nil then on = not d.watch[id] end
  d.watch[id] = on and true or nil
  list, gear = nil, nil
  return on and true or false
end

function D.IsCloth(id)
  local instant = C_Item and C_Item.GetItemInfoInstant or rawget(_G, "GetItemInfoInstant")
  if not instant then return false end
  local ok, _, _, _, _, _, class, sub = pcall(instant, id)
  return ok and class == 7 and sub == 5 or false
end

-- what this account sold at the auction house lately: { [id] = units }, an id found by name where the mail had none
function D.Sold(days)
  local d = DB()
  local out, now = {}, I.Now()
  local instant = C_Item and C_Item.GetItemInfoInstant
  for _, r in pairs(d and type(d.chars) == "table" and d.chars or {}) do
    for _, s in pairs(type(r) == "table" and type(r.sales) == "table" and r.sales or {}) do
      if type(s) == "table" and not s.vendor and (s.t or 0) >= now - (days or D.SOLD_DAYS) * 86400 then
        if not s.id and instant and s.name then s.id = instant(s.name) end
        if s.id then out[s.id] = (out[s.id] or 0) + (s.n or 1) end
      end
    end
  end
  return out
end

-- sold one at a time: the auction house's list said so (a sweep since you logged in), or it doesn't stack
function D.Single(id)
  if D.OneEach(id) then return true end
  local info = C_Item and C_Item.GetItemInfo or rawget(_G, "GetItemInfo")
  if not info then return false end
  local ok, _, _, _, _, _, _, _, stack = pcall(info, id)
  return ok and stack == 1 or false
end

function D.List()
  if list and GetTime() - listAt < D.LIST_AGAIN then return list end
  local out, seen = {}, {}
  local function add(id)
    id = tonumber(id)
    if id and not seen[id] and #out < D.MAX then seen[id] = true out[#out + 1] = id end
  end
  -- what you pinned that stacks: first, searched every 5 minutes with the rest (one at a time: the watch list)
  local pins = {}
  for id in pairs(D.Pinned()) do if tonumber(id) and not D.Single(tonumber(id)) then pins[#pins + 1] = tonumber(id) end end
  table.sort(pins)
  for _, id in ipairs(pins) do add(id) end
  local sources = {}
  for k in pairs(wants) do sources[#sources + 1] = k end
  table.sort(sources)
  for _, k in ipairs(sources) do for _, id in ipairs(wants[k]) do add(id) end end
  local sold, ids = D.Sold(), {}
  for id in pairs(sold) do ids[#ids + 1] = id end
  table.sort(ids, function(a, b) if sold[a] ~= sold[b] then return sold[a] > sold[b] end return a < b end)
  for _, id in ipairs(ids) do add(id) end
  local cloth = {}
  local ok, items = pcall(I.Items)
  for id in pairs(ok and type(items) == "table" and items or {}) do
    if D.IsCloth(id) then
      local _, listed = MW.Item(id)
      if (listed or 0) > 0 then cloth[#cloth + 1] = { id = id, n = listed } end
    end
  end
  table.sort(cloth, function(a, b) if a.n ~= b.n then return a.n > b.n end return a.id < b.id end)
  for _, c in ipairs(cloth) do add(c.id) end
  list, listAt = out, GetTime()
  return out
end

-- the one waiting longest, if any has waited D.EVERY
function D.Pick()
  local best, bestAt
  local now = GetTime()
  for _, id in ipairs(D.List()) do
    local at = lastAt[id] or -math.huge
    if now - at >= D.EVERY and (not best or at < bestAt) then best, bestAt = id, at end
  end
  return best
end

---------------------------------------------------------------------------------------------------------------------
-- The watch list

-- An item's lowest price and how many were up in the last whole sweep of the house's list; 0, 0 when it wasn't there.
-- From the sweep, not the newest search: a search of ours would make every watched item its own newest figure.
function D.Listed(id)
  local w = sweepWas
  return w and w.b[id] or 0, w and w.q[id] or 0
end

function D.Gear()
  if gear and GetTime() - gearAt < D.LIST_AGAIN then return gear end
  local rotation = {}
  for _, id in ipairs(D.List()) do rotation[id] = true end   -- already searched every 5 minutes
  local out, seen = {}, {}
  local function fill(c)
    table.sort(c, function(a, b) if a.w ~= b.w then return a.w > b.w end return a.id < b.id end)
    for _, e in ipairs(c) do
      if #out < D.GEAR_MAX and not seen[e.id] then seen[e.id] = true out[#out + 1] = e.id end
    end
  end
  -- pinned: listed or not (so it's seen when one comes up), the most gold listed first
  local pins = {}
  for pin in pairs(D.Pinned()) do
    local id = tonumber(pin)
    if id and D.Single(id) and not rotation[id] then
      local b, q = D.Listed(id)
      pins[#pins + 1] = { id = id, w = b * q }
    end
  end
  fill(pins)
  -- the rest: what the last whole sweep of the house's list had up, one at a time, from D.GEAR_LEAST
  local auto = {}
  for id in pairs(sweepWas and sweepWas.q or {}) do
    if D.OneEach(id) and not rotation[id] and not seen[id] then
      local b, q = D.Listed(id)
      if b >= D.GEAR_LEAST and q > 0 then auto[#auto + 1] = { id = id, w = b * q } end
    end
  end
  fill(auto)
  gear, gearAt = out, GetTime()
  return out
end

-- the one waiting longest, if any has waited D.GEAR_EVERY
function D.GearPick()
  local best, bestAt
  local now = GetTime()
  for _, id in ipairs(D.Gear()) do
    local at = lastAt[id] or -math.huge
    if now - at >= D.GEAR_EVERY and (not best or at < bestAt) then best, bestAt = id, at end
  end
  return best
end

---------------------------------------------------------------------------------------------------------------------
-- Jumps

-- The auction house's list during a sweep of ours: { [id] = { b = lowest, q = how many } }, the whole list so far, or
-- (part) the rows a new page added. A thing in more than one row (gear in its versions) is added up over the pages.
function D.Looked(ids, part)
  local A = MW.AH
  local at = A and A.Sweeping and A.Sweeping()
  if not at then return end   -- your own browsing: a part of the list
  -- the whole list so far takes the place of what was met; only a new page's rows add to it
  if not (part and sweepNow and sweepNow.at == at) then sweepNow = { at = at, n = 0, b = {}, q = {} } end
  local b, q = sweepNow.b, sweepNow.q
  for id, e in pairs(ids or {}) do
    if e.b and (e.q or 0) > 0 then
      if not q[id] then
        sweepNow.n = sweepNow.n + 1
        q[id], b[id] = e.q, e.b
      else
        q[id] = q[id] + e.q
        if e.b < b[id] then b[id] = e.b end
      end
    end
  end
end

-- What left between two sweeps' figures for one item, in copper at the lowest price before, or nil when it's no jump.
function D.JumpWorth(b0, q0, b1, q1)
  if not (b0 and q0 and b1 and q1) or q0 <= 0 or q1 <= 0 then return nil end   -- gone altogether: nothing to search
  local gone = q0 - q1
  local dropped = gone >= D.JUMP_UNITS and gone >= q0 * D.JUMP_DROP
  local rose = b1 >= b0 * (1 + D.JUMP_RISE)
  local bottom = gone >= 1 and b1 > b0
  if not (dropped or rose or bottom) then return nil end
  local worth = math.max(gone, rose and 1 or 0) * b0
  return worth >= D.JUMP_WORTH and worth or nil
end

-- A sweep reached the end of the list: against the whole one before, what jumped waits for its search.
function D.Swept(whole)
  local now, was = sweepNow, sweepWas
  sweepNow = nil
  if not now then return end
  -- one that ended because a page never came stopped part way (AH tells its listeners): never the list's size
  if whole == false then return end
  now.t = GetTime()
  -- one that came up short of the one before (a page never came) stopped part way: it can't say what left
  if was and now.n < was.n * D.SWEEP_SHORT then
    -- unless the list itself shrank. Until 11 Dec 2026 the mark never came down, and after an evening's sweep no
    -- sweep of a smaller list late at night was whole again that session: no jumps, and the watch list stood still.
    -- As Record's: sweeps that keep ending at the same smaller size are the list's size now. And one with nothing
    -- to be compared with (the last whole one is older than D.JUMP_FRESH) can call nothing a jump. Never one under
    -- half the list: that stopped part way.
    shortRun = (shortN and math.abs(now.n - shortN) <= shortN * (1 - D.SWEEP_SHORT)) and shortRun + 1 or 1
    shortN = now.n
    local stale = now.t - was.t > D.JUMP_FRESH
    if now.n < was.n * D.SWEEP_SHRINK_MIN or not (stale or shortRun >= D.SWEEP_SHORT_RUN) then return end
  end
  shortN, shortRun = nil, 0
  sweepWas, gear = now, nil   -- and the watch list is worked out from this one
  if not (D.On() and was and now.t - was.t <= D.JUMP_FRESH) then return end
  for id, q0 in pairs(was.q) do
    local worth = D.JumpWorth(was.b[id], q0, now.b[id], now.q[id])
    local j = jumps[id]
    if worth and not (j and not j.follow and j.worth >= worth) then
      jumps[id] = { worth = worth, at = now.t, each = D.OneEach(id) }
    end
  end
  -- the most worth of each kind kept (a second search of one already made isn't dropped for a new jump)
  for _, each in ipairs({ false, true }) do
    local first = {}
    for id, j in pairs(jumps) do if not j.follow and j.each == each then first[#first + 1] = id end end
    table.sort(first, function(a, b) if jumps[a].worth ~= jumps[b].worth then return jumps[a].worth > jumps[b].worth end return a < b end)
    for i = math.floor(D.JUMP_MAX / 2) + 1, #first do jumps[first[i]] = nil end
  end
end

-- Sold one at a time (gear): the auction house's list gave it a version to search for (MW.NoteBrowse keeps it).
function D.OneEach(id) return (MW.S.keys and MW.S.keys[id]) ~= nil end

function D.Jumps()
  local out, now = {}, GetTime()
  for id, j in pairs(jumps) do
    if not j.follow and now - j.at > D.JUMP_KEEP then jumps[id] = nil
    elseif j.follow and now - j.due > D.JUMP_KEEP then jumps[id] = nil
    else out[#out + 1] = { id = id, worth = j.worth, at = j.at, follow = j.follow, due = j.due, each = j.each } end
  end
  -- a jump just seen before a second search; second searches by when they're due
  table.sort(out, function(a, b)
    if (a.follow and true or false) ~= (b.follow and true or false) then return not a.follow end
    if a.follow then if a.due ~= b.due then return a.due < b.due end return a.id < b.id end
    if a.worth ~= b.worth then return a.worth > b.worth end
    return a.id < b.id
  end)
  -- the jumps just seen, the kinds in turn: the most worth that stacks, the most worth sold one at a time, and so on
  local kinds, rest = { {}, {} }, {}
  for _, j in ipairs(out) do
    if j.follow then rest[#rest + 1] = j else local k = kinds[j.each and 2 or 1] k[#k + 1] = j end
  end
  local mixed = {}
  for i = 1, math.max(#kinds[1], #kinds[2]) do
    if kinds[1][i] then mixed[#mixed + 1] = kinds[1][i] end
    if kinds[2][i] then mixed[#mixed + 1] = kinds[2][i] end
  end
  for _, j in ipairs(rest) do mixed[#mixed + 1] = j end
  return mixed
end

-- The jump to search now, if any: a second search only once it's due.
function D.JumpPick()
  local now = GetTime()
  for _, j in ipairs(D.Jumps()) do
    if not j.follow or now >= j.due then return j.id end
  end
end

local function Selling()
  local f = rawget(_G, "AuctionHouseFrame")
  if type(f) ~= "table" then return false end
  for _, k in ipairs({ "CommoditiesSellFrame", "ItemSellFrame" }) do
    local s = rawget(f, k)
    if type(s) == "table" and s.IsVisible and s:IsVisible() then return true end
  end
  return false
end

function D.Pump()
  local A = MW.AH
  if not (D.On() and MW.S.ahOpen and A and (not MW.On or MW.On())) then cur = nil return end
  if cur and GetTime() - cur.at > 10 then cur = nil end
  if cur or GetTime() < nextAt then return end
  if MW.ScanFirst and MW.ScanFirst() then return end
  if not A.Ready() or (A.Busy and A.Busy()) or (A.UserQuiet and A.UserQuiet()) or Selling() then return end
  -- vendor flips go first: a check or buy out or waiting, a sweep's find to check, another add-on holding the house
  -- (Flips.lua), or a sweep under way
  local Fl = MW.Flips
  if Fl and (Fl.Waiting() or Fl.Held()) then return end
  if A.Sweeping and A.Sweeping() then return end
  -- a jump goes ahead of the rotation, but not twice running while a rotation item is due
  local jump, turn = D.JumpPick(), D.Pick()
  -- the watch list has one search in D.GEAR_TURN while the rotation has an item due, and any when it has none
  local watched, isGear = D.GearPick(), false
  if watched and (not turn or sinceGear >= D.GEAR_TURN - 1) then turn, isGear = watched, true end
  local id = (jump and not (jumpTurn and turn)) and jump or turn or jump
  if not id then return end
  jumpTurn = id == jump
  if not jumpTurn then sinceGear = isGear and 0 or sinceGear + 1 end
  if jumpTurn then
    local j = jumps[id]
    -- searched: once more in a while, to see what followed; a second search is the last
    if j.follow then jumps[id] = nil
    else jumps[id] = { worth = j.worth, at = j.at, each = j.each, follow = true, due = GetTime() + D.JUMP_FOLLOW } end
  end
  cur, nextAt = { id = id, at = GetTime() }, GetTime() + D.GAP
  lastAt[id] = GetTime()   -- tried: not again for D.EVERY, answered or not
  A.Search(id)
end

function D.Answered(id, full)
  if not full then return end
  lastAt[id] = GetTime()
  if cur and cur.id == id then cur = nil end
end

function D.Start()
  if MW.AH and MW.AH.OnResults then MW.AH.OnResults(function(_, id, _, full) D.Answered(id, full) end) end
  if MW.OnBrowseAll then MW.OnBrowseAll(function(ids, part) pcall(D.Looked, ids, part) end, "jumps") end
  if MW.AH and MW.AH.OnSwept then MW.AH.OnSwept(function(_, _, whole) pcall(D.Swept, whole) end) end
  C_Timer.NewTicker(1, function()
    local ok, err = pcall(D.Pump)
    if not ok then I.Log("measure: %s", tostring(err)) end
  end)
end

-- for tests
function D.Reset()
  wants, lastAt, nextAt, cur, list, listAt = {}, {}, 0, nil, nil, nil
  sweepNow, sweepWas, jumps, jumpTurn = nil, nil, {}, false
  shortN, shortRun = nil, 0
  gear, gearAt, sinceGear = nil, nil, 0
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function()
  local ok, err = pcall(D.Start)
  if not ok then I.Log("measure: %s", tostring(err)) end
end)
