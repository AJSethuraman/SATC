-- Flags: what an item is wanted for, beyond the market itself (the Darkmoon Faire takes it, a Craftsman's Writ asks
-- for it). Each has an icon, a line in the item's tooltip, a line under the item's name on its page, and a list of its
-- own in the market window. The owner, 10 Dec 2026: "for DMF and other flags - those are important, and should be have
-- maybe an icon added to them", and "filtering to stuff like DMF would also be a good market report".
--
--   Marketwright.Flags.Add(f)     a flag: { key, name, icon = an item whose icon it shows, Has(id) -> true or nil,
--                                 Tip(id) -> the tooltip's right side, Line(id) -> the page's line, hot = function()
--                                 true while it's on (the tooltip row goes orange), Head() -> its list's line in the
--                                 market window }
--   Marketwright.Flags.Of(id)     the flags an item has, in the order added
--   Marketwright.Flags.Icon(f)    "|T...|t" for its icon, "" while the game hasn't the item
--   Marketwright.Flags.Line(id)   the page's line: every flag's, icon first, joined with " · "; nil without a flag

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
function G.Icon(f, size)
  local get = (C_Item and C_Item.GetItemIconByID) or rawget(_G, "GetItemIcon")
  local tex = f.icon and get and get(f.icon)
  return tex and ("|T" .. tex .. ":" .. (size or G.ICON) .. "|t") or ""
end

local function Join(icon, text) return icon ~= "" and (icon .. " " .. text) or text end

function G.Line(id)
  local bits = {}
  for _, f in ipairs(G.Of(id)) do
    local line = f.Line and f.Line(id)
    if line then bits[#bits + 1] = Join(G.Icon(f), line) end
  end
  return #bits > 0 and table.concat(bits, " · ") or nil
end

-- the tooltip: a row each, under Marketwright's, even for an item no scan has seen
MW.OnTip(function(id)
  local rows = {}
  for _, f in ipairs(G.Of(id)) do
    local right = f.Tip and f.Tip(id)
    if right then rows[#rows + 1] = { Join(G.Icon(f), f.name), right, (f.hot and f.hot()) and "warn" or "dim" } end
  end
  return rows
end)
