-- What merchants charge: each item a merchant you opened sells for gold, one each, account-wide (with your
-- reputation's discount). Craftwright kept these itself (CraftwrightDB.vendor, .vendorLimited) until the owner,
-- 10 Dec 2026: "move merchant prices into Marketwright too". Marketwright records them now and Craftwright reads them.
--
--   Marketwright.Vendor.Price(id)     what a merchant with no limit asked for one, or nil
--   Marketwright.Vendor.Limited(id)   what a merchant with only a few (fish, a recipe) asked, or nil
--   Marketwright.Vendor.Record()      keep what the open merchant asks; returns how many
--   Marketwright.Vendor.Count()       how many items the open merchant has
--   Marketwright.Vendor.Item(i)       its i-th: { id, price (for a bundle of stack), stack, left (how many it has; -1
--                                     or nil: no limit), buyable, extended (paid in something besides gold) }, or nil
local MW = Marketwright
local V = {}
MW.Vendor = V

local function DB()
  local d = MarketwrightDB
  return type(d) == "table" and d or nil
end

function V.Price(id)
  local d = DB()
  local v = d and d.vendor and d.vendor[tonumber(id) or id]
  return v and v > 0 and v or nil
end

function V.Limited(id)
  local d = DB()
  local v = d and d.vendorLimited and d.vendorLimited[tonumber(id) or id]
  return v and v > 0 and v or nil
end

function V.Count()
  local f = (C_MerchantFrame and C_MerchantFrame.GetNumItems) or GetMerchantNumItems
  return f and f() or 0
end

-- WoW Forever gives a merchant's items in a table (C_MerchantFrame.GetItemInfo) where older clients had
-- GetMerchantItemInfo; both are read.
function V.Item(i)
  local id = GetMerchantItemID and GetMerchantItemID(i)
  if not id then
    local linkOf = (C_MerchantFrame and C_MerchantFrame.GetItemLink) or GetMerchantItemLink
    local link = linkOf and linkOf(i)
    id = link and tonumber(link:match("item:(%d+)"))
  end
  local price, stack, left, buyable, ext
  if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
    local info = C_MerchantFrame.GetItemInfo(i)
    if type(info) ~= "table" then return nil end
    price, stack, left, buyable, ext = info.price, info.stackCount, info.numAvailable, info.isPurchasable, info.hasExtendedCost
  elseif GetMerchantItemInfo then
    local name, _, p, q, avail, ok, _, e = GetMerchantItemInfo(i)
    if not name then return nil end
    price, stack, left, buyable, ext = p, q, avail, ok, e
  else
    return nil
  end
  return { id = id, price = price, stack = stack, left = left, buyable = buyable, extended = ext }
end

-- One with no limit goes in vendor; one with a few in vendorLimited, unless a merchant has been seen with no limit.
local function Keep(d, id, each, limited)
  if limited then
    if not (d.vendor and d.vendor[id]) then
      d.vendorLimited = d.vendorLimited or {}
      d.vendorLimited[id] = each
    end
  else
    d.vendor = d.vendor or {}
    d.vendor[id] = each
    if d.vendorLimited then d.vendorLimited[id] = nil end
  end
end

function V.Record()
  local d = DB()
  if not d then return 0 end
  local n = 0
  for i = 1, V.Count() do
    local m = V.Item(i)
    if m and m.id and (m.price or 0) > 0 and not m.extended then
      Keep(d, m.id, math.floor(m.price / math.max(1, m.stack or 1) + 0.5), m.left and m.left >= 0)
      n = n + 1
    end
  end
  return n
end

-- What Craftwright had kept, handed over once (vendorHandedOver: when): what Marketwright has seen since wins.
-- Craftwright's own are left where they were, as the flips' carry-over leaves its keys (F.CarryOver): a Craftwright
-- from before 10 Dec 2026 still reads them, and until 11 Dec 2026 a newer Marketwright beside it wiped them at every
-- login. A login without Craftwright's save doesn't count as the hand-over.
function V.HandOver()
  local d, cw = DB(), rawget(_G, "CraftwrightDB")
  if not (d and type(cw) == "table") or d.vendorHandedOver then return end
  for id, each in pairs(type(cw.vendorLimited) == "table" and cw.vendorLimited or {}) do
    if not (d.vendorLimited and d.vendorLimited[id]) then Keep(d, id, each, true) end
  end
  for id, each in pairs(type(cw.vendor) == "table" and cw.vendor or {}) do
    if not (d.vendor and d.vendor[id]) then Keep(d, id, each, false) end
  end
  d.vendorHandedOver = (GetServerTime and GetServerTime()) or true
end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "MERCHANT_SHOW", "MERCHANT_UPDATE" }) do ev:RegisterEvent(e) end
ev:SetScript("OnEvent", function(_, e)
  if e == "PLAYER_LOGIN" then pcall(V.HandOver) else pcall(V.Record) end
end)
