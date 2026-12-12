-- Alt over armor or a weapon: what disenchanting it gives, each result's chance and price, what one disenchant comes
-- to (an estimate), and which is best of that, selling it, or a vendor. The owner, 11 Dec 2026: "i want to see what
-- happens when you disenchant and sell something in a tooltip - maybe alt".
dofile(TEST_ROOT .. "/stubs.lua")
time = time or os.time
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
C_ChatInfo = C_ChatInfo or {}
C_ChatInfo.RegisterAddonMessagePrefix = function() return true end
C_ChatInfo.SendAddonMessage = function() return 0 end
function IsInGuild() return false end
-- the game's item info with quality, item level, slot and class (stubs.lua leaves them out)
C_Item.GetItemInfo = function(id)
  local i = ITEMS[id]
  if not i then return nil end
  return i.name, "link", i.q or 1, i.lvl or 1, 1, "", "", i.stack, i.slot or "", i.icon, i.sell, i.class or 0
end
for _, f in ipairs({ "Marketwright.lua", "Restore.lua", "Errors.lua", "Kit.lua", "AH.lua", "Inventory.lua", "Sync.lua",
                     "Record.lua", "Demand.lua", "Flips.lua", "History.lua", "Vendor.lua", "Disenchant.lua" }) do
  assert(loadfile(MW_ROOT .. "/" .. f))("Marketwright", {})
end
local MW = Marketwright
local D = MW.Disenchant
FireEvent("ADDON_LOADED", "Marketwright")
MarketwrightDB.autoScan = false
FireEvent("PLAYER_LOGIN")
Advance(0.1)

ITEMS[10940] = { name = "Strange Dust", icon = 1, stack = 20, sell = 0 }
ITEMS[10939] = { name = "Greater Magic Essence", icon = 1, stack = 10, sell = 0 }
ITEMS[10978] = { name = "Small Glimmering Shard", icon = 1, stack = 20, sell = 0 }
ITEMS[11084] = { name = "Large Glimmering Shard", icon = 1, stack = 20, sell = 0 }
ITEMS[6585] = { name = "Green Boots", icon = 1, stack = 1, sell = 300, q = 2, lvl = 18, class = 4, slot = "INVTYPE_FEET" }
ITEMS[6586] = { name = "Green Sword", icon = 1, stack = 1, sell = 300, q = 2, lvl = 18, class = 2, slot = "INVTYPE_WEAPON" }
ITEMS[6587] = { name = "Blue Ring", icon = 1, stack = 1, sell = 500, q = 3, lvl = 28, class = 4, slot = "INVTYPE_FINGER" }
ITEMS[6588] = { name = "Little Blue Ring", icon = 1, stack = 1, sell = 50, q = 3, lvl = 10, class = 4, slot = "INVTYPE_FINGER" }
ITEMS[6589] = { name = "Green Tabard", icon = 1, stack = 1, sell = 50, q = 2, lvl = 20, class = 4, slot = "INVTYPE_TABARD" }
ITEMS[6590] = { name = "White Boots", icon = 1, stack = 1, sell = 50, q = 1, lvl = 20, class = 4, slot = "INVTYPE_FEET" }
ITEMS[2589] = { name = "Linen Cloth", icon = 1, stack = 20, sell = 10, q = 1, lvl = 5, class = 7 }
local now = MW.I.Now()
Seen(10940, { b = 100, q = 50, v = 100, t = now })     -- 1s
Seen(10939, { b = 800, q = 20, v = 800, t = now })     -- 8s
Seen(10978, { b = 1200, q = 10, v = 1200, t = now })   -- 12s
Seen(6585, { b = 900, q = 2, v = 900, t = now })       -- the boots sell for 9s

-- the table: green armor 16-20 is dust-heavy, a weapon of the same level essence-heavy
local a = D.Results(6585)
check(a and a[1][1] == 10940 and a[1][4] == 75 and a[2][1] == 10939 and a[2][4] == 20 and a[3][4] == 5, "green armor 18: 75% dust, 20% essence, 5% shard")
local w = D.Results(6586)
check(w and w[1][1] == 10939 and w[1][4] == 75 and w[2][1] == 10940, "green weapon 18: 75% essence first")
for _, band in ipairs({ D.GREEN, D.BLUE, D.PURPLE }) do
  for _, b in ipairs(band) do
    for k = 3, 4 do
      local rs = b[k]
      if rs then local sum = 0 for _, r in ipairs(rs) do sum = sum + r[4] end check(sum == 100, "chances add to 100 at " .. b[1] .. "-" .. b[2]) end
    end
  end
end
check(D.Results(6587)[1][1] == 11084, "blue 28: a Large Glimmering Shard")
check(D.Results(6588) == false, "blue 10: Forever allows it, no source says what it gives")
check(D.Results(6589) == nil, "a tabard: none")
check(D.Results(6590) == nil, "white: none")
check(D.Results(2589) == nil, "not gear: none")

-- what one comes to: 75% x 2.5 x 1s + 20% x 1.5 x 8s + 5% x 1 x 12s = 1s 87.5c + 2s 40c + 60c = 4s 87.5c, 4s 88c
local o = D.Of(6585)
check(o and o.total == 488, "one disenchant: 4s 88c (got " .. tostring(o and o.total) .. ")")
check(o.sell == 900 and o.vendor == 300, "sells for 9s, a vendor pays 3s")
local best, by = D.Best(o)
check(best == "Sell it" and by == 900 - 488, "best: sell it, by 4s 12c")
ITEMS[6591] = { name = "Unseen Boots", icon = 1, stack = 1, sell = 0, q = 2, lvl = 18, class = 4, slot = "INVTYPE_FEET" }
local lone = D.Of(6591)
check(lone and lone.total and not lone.sell and not lone.vendor and D.Best(lone) == nil, "nothing to compare with: no best")

local tip = {}
local fakeTip = { AddDoubleLine = function(self, l, r) tip[#tip + 1] = l .. " | " .. r end,
                  AddLine = function(self, l) tip[#tip + 1] = l end }
local function plain(s) return (s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
local function Tip(id, name)
  tip = {}
  fakeTip.GetItem = function() return name, "|cffffffff|Hitem:" .. id .. "::::::::20:::::|h[" .. name .. "]|h|r" end
  GameTooltip.scripts.OnTooltipSetItem(fakeTip)
  return plain(table.concat(tip, "\n"))
end
local t = Tip(6585, "Green Boots")
check(not t:find("Disenchant", 1, true), "no Alt: nothing (got " .. t .. ")")
ALT = true
t = Tip(6585, "Green Boots")
check(t:find("  Disenchant | Est: " .. MW.Money(488), 1, true), "Alt: the estimate (got " .. t .. ")")
check(t:find("    2-3 Strange Dust | 75%  " .. MW.Money(100) .. " each", 1, true), "each result: amount, chance, price")
check(t:find("    1 Small Glimmering Shard | 5%", 1, true), "one: no range")
check(t:find("  Vendor | " .. MW.Money(300), 1, true), "what a vendor pays")
check(t:find("  Best | Sell it, +" .. MW.Money(412), 1, true), "the best, and by how much")
check(t:find("Disenchant", 1, true) > t:find("Price |", 1, true), "under the price")
-- the dust gets dear: disenchant wins
Seen(10940, { b = 500, q = 50, v = 500, t = now })
t = Tip(6585, "Green Boots")
check(t:find("  Best | Disenchant, +", 1, true), "dust at 5s: disenchant is best (got " .. t .. ")")
-- an unpriced result
ITEMS[11084].name = "Large Glimmering Shard"
t = Tip(6587, "Blue Ring")
check(t:find("Disenchant | not all priced", 1, true) and t:find("Large Glimmering Shard | 100%  no price", 1, true) and not t:find("Best", 1, true), "unpriced: said, no best (got " .. t .. ")")
t = Tip(6588, "Little Blue Ring")
check(t:find("Disenchant | not known", 1, true), "no source: not known (got " .. t .. ")")
t = Tip(2589, "Linen Cloth")
check(not t:find("Disenchant", 1, true), "cloth: nothing")
ALT = false

-- pressing Alt never calls RefreshData (it tainted the tooltip over players and NPCs; unit_tipmodifier.lua has the
-- item path)
local refreshed = 0
GameTooltip.RefreshData = function() refreshed = refreshed + 1 end
GameTooltip.IsShown = function() return true end
FireEvent("MODIFIER_STATE_CHANGED", "LALT", 1)
FireEvent("MODIFIER_STATE_CHANGED", "RALT", 0)
check(refreshed == 0, "Alt down and up: never RefreshData (got " .. refreshed .. ")")

print(fails == 0 and "TIP DISENCHANT OK" or ("TIP DISENCHANT FAILS " .. fails))
if fails > 0 then error(fails .. " check(s) failed") end
