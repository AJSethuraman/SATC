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

local MW = Marketwright
local I = MW.I
local D = {}
MW.Demand = D

D.EVERY = 300        -- seconds between two searches of one item
D.GAP = 12           -- seconds between two of ours
D.MAX = 24           -- items in the rotation
D.SOLD_DAYS = 14     -- what you sold this lately is measured
D.LIST_AGAIN = 60    -- seconds before the list is worked out again

local wants = {}     -- [source] = { id, ... }
local lastAt = {}    -- [id] = GetTime() of the last full answer for it, anyone's search
local nextAt, cur, list, listAt = 0, nil, nil, nil

local function DB() return I.DB and I.DB() end

function D.On()
  local d = DB()
  return d ~= nil and d.measure ~= false
end

function D.Want(source, ids)
  wants[source] = type(ids) == "table" and ids or nil
  list = nil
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

function D.List()
  if list and GetTime() - listAt < D.LIST_AGAIN then return list end
  local out, seen = {}, {}
  local function add(id)
    id = tonumber(id)
    if id and not seen[id] and #out < D.MAX then seen[id] = true out[#out + 1] = id end
  end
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
  local id = D.Pick()
  if not id then return end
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
  C_Timer.NewTicker(1, function()
    local ok, err = pcall(D.Pump)
    if not ok then I.Log("measure: %s", tostring(err)) end
  end)
end

-- for tests
function D.Reset() wants, lastAt, nextAt, cur, list, listAt = {}, {}, 0, nil, nil, nil end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function()
  local ok, err = pcall(D.Start)
  if not ok then I.Log("measure: %s", tostring(err)) end
end)
