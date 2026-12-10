-- Flags: what an item is wanted for, beyond the market itself (the Darkmoon Faire takes it, a Craftsman's Writ asks
-- for it). Each has an icon, a line in the item's tooltip, a line under the item's name on its page, and a list of its
-- own in the market window. The owner, 10 Dec 2026: "for DMF and other flags - those are important, and should be have
-- maybe an icon added to them", and "filtering to stuff like DMF would also be a good market report".
--
--   Marketwright.Flags.Add(f)     a flag: { key, name, icon = an item whose icon it shows, Has(id) -> true or nil,
--                                 Tip(id) -> the tooltip's right side, Line(id) -> the page's line, hot = function()
--                                 true while it's on (the tooltip row goes orange; given the item), Head() -> its
--                                 list's line in the market window, and for a flag whose items differ (holidays)
--                                 IconFor(id) and NameFor(id); More(id) -> { { left, right } } rows under its own }
--   Marketwright.Flags.Of(id)     the flags an item has, in the order added
--   Marketwright.Flags.Icon(f)    "|T...|t" for its icon, "" while the game hasn't the item
--   Marketwright.Flags.Lines(id)  the page's lines under the item's name: a flag's each, icon first

local MW = Marketwright
local G = { list = {} }
MW.Flags = G

function G.Add(f) G.list[#G.list + 1] = f return f end

function G.Of(id)
  id = tonumber(id)
  local out = {}
  if not id then return out end
  for _, f in ipairs(G.list) do
    local ok, has = pcall(f.Has, id)
    if ok and has then out[#out + 1] = f end
  end
  return out
end

G.ICON = 14
-- a flag's icon, or for one item its own (f.IconFor(id): a holiday's)
local function IconItem(f, id) return (id and f.IconFor and f.IconFor(id)) or f.icon end
function G.Icon(f, size, id)
  local get = (C_Item and C_Item.GetItemIconByID) or rawget(_G, "GetItemIcon")
  local icon = IconItem(f, id)
  local tex = icon and get and get(icon)
  return tex and ("|T" .. tex .. ":" .. (size or G.ICON) .. "|t") or ""
end

local function Join(icon, text) return icon ~= "" and (icon .. " " .. text) or text end

function G.Lines(id)
  local out = {}
  for _, f in ipairs(G.Of(id)) do
    local ok, line = pcall(function() return f.Line and f.Line(id) end)
    if ok and line then out[#out + 1] = Join(G.Icon(f, nil, id), line) end
  end
  return out
end

-- the tooltip: a row each, under Marketwright's, even for an item no scan has seen
MW.OnTip(function(id)
  local rows = {}
  for _, f in ipairs(G.Of(id)) do
    local right = f.Tip and f.Tip(id)
    local name = f.NameFor and f.NameFor(id) or f.name
    if right then rows[#rows + 1] = { Join(G.Icon(f, nil, id), name), right, (f.hot and f.hot(id)) and "warn" or "dim" } end
    -- rows under it (f.More): a writ's price, what a writ wants
    local ok, more = pcall(function() return f.More and f.More(id) end)
    for _, r in ipairs(ok and more or {}) do rows[#rows + 1] = { "   " .. r[1], r[2], "dim" } end
  end
  return rows
end)

-- On the items themselves (the owner, 10 Dec 2026: "i want an icon for these in the actual items, not just in the tool
-- tip"): the first flag's icon in the top left corner of the item's own icon, in your bags and in the auction house's
-- browse list; beside its name in Marketwright's lists (G.Mark). Bags and the auction house are Blizzard's frames as
-- the forever branch of its UI source has them (Mainline ContainerFrame.lua, Blizzard_AuctionHouseItemList.lua).
--
--   Marketwright.Flags.IconOf(id)        the texture of the item's first flag's icon, or nil
--   Marketwright.Flags.Badge(frame, id, on)  shows it on a frame (in the corner of `on`, else the frame), or hides it
--   Marketwright.Flags.Mark(id)          "|T...|t " for a list's name cell, "" without a flag

G.BADGE = 14

function G.IconOf(id)
  local f = id and G.Of(id)[1]
  local get = (C_Item and C_Item.GetItemIconByID) or rawget(_G, "GetItemIcon")
  local icon = f and IconItem(f, id)
  return icon and get and get(icon) or nil
end

function G.Mark(id)
  local f = id and G.Of(id)[1]
  local icon = f and G.Icon(f, 12, id) or ""
  return icon ~= "" and (icon .. " ") or ""
end

function G.Badge(frame, id, on)
  if not (frame and frame.CreateTexture) then return end
  local tex = G.IconOf(tonumber(id))
  if not tex then
    if frame.mwFlag then frame.mwFlag:Hide() end
    return
  end
  local t = frame.mwFlag
  if not t then
    t = frame:CreateTexture(nil, "OVERLAY", nil, 7)
    t:SetSize(G.BADGE, G.BADGE)
    frame.mwFlag = t
  end
  t:ClearAllPoints()
  t:SetPoint("TOPLEFT", on or frame, "TOPLEFT", -2, 2)
  t:SetTexture(tex)
  t:Show()
end

-- bags: after a bag frame draws its items
function G.BagItems(frame)
  if not (frame and frame.EnumerateValidItems and C_Container and C_Container.GetContainerItemID) then return end
  for _, b in frame:EnumerateValidItems() do
    local ok, id = pcall(C_Container.GetContainerItemID, b:GetBagID(), b:GetID())
    G.Badge(b, ok and id or nil)
  end
end

function G.HookBags()
  if not hooksecurefunc then return end
  G.bagHooked = G.bagHooked or {}
  local frames = { rawget(_G, "ContainerFrameCombinedBags") }
  for i = 1, (rawget(_G, "NUM_CONTAINER_FRAMES") or 13) do frames[#frames + 1] = rawget(_G, "ContainerFrame" .. i) end
  for _, f in ipairs(frames) do
    if type(f) == "table" and f.UpdateItems and not G.bagHooked[f] then
      G.bagHooked[f] = true
      hooksecurefunc(f, "UpdateItems", G.BagItems)
    end
  end
end

-- the auction house's browse list: each row as it's shown (its rowData.itemKey.itemID), on the row's item icon
local function RowIcon(row)
  for _, c in ipairs(row.cells or {}) do if c.Icon then return c.Icon end end
end
function G.AHRow(row)
  local d = row and row.rowData
  local key = type(d) == "table" and d.itemKey
  G.Badge(row, type(key) == "table" and key.itemID or nil, RowIcon(row))
end

function G.HookAH()
  local ah = rawget(_G, "AuctionHouseFrame")
  local list = type(ah) == "table" and ah.BrowseResultsFrame and ah.BrowseResultsFrame.ItemList
  local box = list and list.ScrollBox
  if not box or G.ahHooked or not (box.RegisterCallback and rawget(_G, "ScrollBoxListMixin")) then return end
  G.ahHooked = true
  local E = ScrollBoxListMixin.Event
  local function All() if box.ForEachFrame then box:ForEachFrame(G.AHRow) end end
  box:RegisterCallback(E.OnInitializedFrame, function(_, row) G.AHRow(row) end, G)
  box:RegisterCallback(E.OnDataRangeChanged, All, G)
end

if CreateFrame then
  local ev = CreateFrame("Frame")
  ev:RegisterEvent("PLAYER_LOGIN")
  ev:RegisterEvent("ADDON_LOADED")
  ev:RegisterEvent("AUCTION_HOUSE_SHOW")
  ev:SetScript("OnEvent", function(_, e)
    if e == "PLAYER_LOGIN" then pcall(G.HookBags) end
    pcall(G.HookAH)
  end)
end
