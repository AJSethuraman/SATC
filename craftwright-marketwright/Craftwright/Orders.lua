-- Orders: the Waylaid Crates and Craftsman's Writs in your bags, filled the cheapest way, one press a step. The owner,
-- 10 Dec 2026: "i have an addon that does writ filling - i want to do that at the cheapest possible and auto fill them
-- and stuff. could build into CW". Their add-on is CraftRoute (theirs, outside this repository), which priced from
-- Hammerprice's scans and queued its buys in a Hammerprice group. Here the prices are Craftwright's and Marketwright's,
-- what's short goes on Craftwright's own list at the auction house (one trip with the route's materials, what you hold
-- counted once), and a writ's item you can make cheaper than buy is crafted (a recipe of yours, its materials bought).
--
-- A Waylaid Crate takes ANY ONE of a few bundles (20 Thorium Bar, or 10 Truesilver Bar, or 2 Dark Iron Bar) and gives
-- Favor. Using the crate and then a stack of the bundle's item puts that stack in (CraftRoute's Fill macro, tested in
-- the game). A Craftsman's Writ is a quest to hand an item to a customer, each writ once a day; a Sealed Writ opens
-- into one of them. Using a writ starts its quest.
--
--   Craftwright.Orders.Plan()       { rows, buys }: a row for each crate and writ in your bags (what goes in, how many
--                                   are short, what those cost the cheapest way), and what to buy at the auction house
--   Craftwright.Orders.Next()       the next press: { kind ("fill", "craft", "open", "accept"), label, macro (using an
--                                   item: the game's secure button) or run (a craft) }, or nil
--   Craftwright.Orders.Buys()       what to buy at the auction house, on Craftwright's own list there (CW.BuildAHList)
--                                   under "For your crates" and "For your writs": { { id, n, head } }
--   Craftwright.Orders.Show()       the panel (/craft orders); it shows itself when you carry a crate or a writ
-- With auto on (CraftwrightDB.ordersAuto, the default), a writ's quest is accepted when you use it, and handed in when
-- you talk to its customer with the item: completed, and its reward taken when there's no choice to make. Not with
-- Craftwright off (/craft off). What's done today and a crate part filled are kept for each character
-- (CraftwrightDB.writDone and orderFill, by CW.Char()).
local _, CW = ...
local O = {}
CW.Orders = O

local function MW() return rawget(_G, "Marketwright") end
local function DB() return rawget(_G, "CraftwrightDB") end

---------------------------------------------------------------------------------------------------------------------
-- Every Waylaid Crate in WoW Forever: the level it opens at, its Favor, whether that Favor is confirmed, and each
-- bundle that fills it (item, id, how many). CraftRoute's CrateData.lua (the owner's, 23 Nov 2026), from outof.games'
-- crate pages; Apprentice Ingots, Apprentice Parts and Journeyman Fabrics checked against the game's tooltips there.
-- Favor is from players' reports; unconfirmed is expected, not seen.
local function C(level, favor, confirmed, ...) return { level = level, favor = favor, confirmed = confirmed, bundles = { ... } } end
local function B(item, id, qty) return { item = item, id = id, qty = qty } end
O.CRATES = {
  ["Waylaid Crate: Apprentice Fabrics"]  = C(10, 10, true,  B("Cured Light Hide", 4231, 2), B("Bolt of Linen Cloth", 2996, 20)),
  ["Waylaid Crate: Journeyman Fabrics"]  = C(10, 20, true,  B("Bolt of Woolen Cloth", 2997, 6), B("Bolt of Silk Cloth", 4305, 10), B("Cured Medium Hide", 4233, 2)),
  ["Waylaid Crate: Expert Fabrics"]      = C(20, 30, true,  B("Bolt of Mageweave", 4339, 8), B("Cured Heavy Hide", 4236, 2)),
  ["Waylaid Crate: Artisan Fabrics"]     = C(35, 40, false, B("Bolt of Runecloth", 14048, 8), B("Cured Thick Hide", 8172, 2)),
  ["Waylaid Crate: Apprentice Ingots"]   = C(10, 10, true,  B("Copper Bar", 2840, 20), B("Tin Bar", 3576, 20), B("Bronze Bar", 2841, 10)),
  ["Waylaid Crate: Journeyman Ingots"]   = C(10, 20, true,  B("Silver Bar", 2842, 10), B("Iron Bar", 3575, 20)),
  ["Waylaid Crate: Expert Ingots"]       = C(20, 30, true,  B("Mithril Bar", 3860, 20), B("Steel Bar", 3859, 15), B("Gold Bar", 3577, 10)),
  ["Waylaid Crate: Artisan Ingots"]      = C(35, 40, false, B("Dark Iron Bar", 11371, 2), B("Truesilver Bar", 6037, 10), B("Thorium Bar", 12359, 20)),
  ["Waylaid Crate: Apprentice Parts"]    = C(10, 10, true,  B("Handful of Copper Bolts", 4359, 16), B("Copper Tube", 4361, 16), B("Copper Modulator", 4363, 4)),
  ["Waylaid Crate: Journeyman Parts"]    = C(10, 20, true,  B("Bronze Tube", 4371, 8), B("Whirring Bronze Gizmo", 4375, 7), B("Bronze Framework", 4382, 4), B("Gold Power Core", 10558, 45)),
  ["Waylaid Crate: Expert Parts"]        = C(20, 30, true,  B("Iron Strut", 4387, 8), B("Mithril Tube", 10559, 5), B("Unstable Trigger", 10560, 12), B("Mithril Casing", 10561, 5)),
  ["Waylaid Crate: Artisan Parts"]       = C(35, 40, false, B("Thorium Widget", 15994, 5), B("Truesilver Transformer", 18631, 5), B("Thorium Tube", 16000, 2)),
  ["Waylaid Crate: Apprentice Herbs"]        = C(10, 5,  true,  B("Peacebloom", 2447, 20), B("Silverleaf", 765, 20), B("Earthroot", 2449, 10), B("Mageroyal", 785, 10), B("Briarthorn", 2450, 10)),
  ["Waylaid Crate: Journeyman Herbs"]        = C(10, 10, true,  B("Stranglekelp", 3820, 10), B("Bruiseweed", 2453, 10), B("Wild Steelbloom", 3355, 10), B("Grave Moss", 3369, 10), B("Kingsblood", 3356, 10)),
  ["Waylaid Crate: Earthly Expert Herbs"]    = C(20, 15, true,  B("Liferoot", 3357, 20), B("Fadeleaf", 3818, 10), B("Goldthorn", 3821, 10), B("Khadgar's Whisker", 3358, 10)),
  ["Waylaid Crate: Flowering Expert Herbs"]  = C(20, 15, true,  B("Wintersbite", 3819, 10), B("Firebloom", 4625, 10), B("Purple Lotus", 8831, 20), B("Arthas' Tears", 8836, 10)),
  ["Waylaid Crate: Earthly Artisan Herbs"]   = C(35, 20, false, B("Golden Sansam", 13464, 10), B("Sungrass", 8838, 20), B("Blindweed", 8839, 10), B("Ghost Mushroom", 8845, 10), B("Gromsblood", 8846, 10)),
  ["Waylaid Crate: Flowering Artisan Herbs"] = C(35, 20, false, B("Dreamfoil", 13463, 20), B("Mountain Silversage", 13465, 20), B("Plaguebloom", 13466, 20), B("Icecap", 13467, 20)),
  ["Waylaid Crate: Apprentice Ore"]  = C(10, 5,  true,  B("Copper Ore", 2770, 20), B("Tin Ore", 2771, 20)),
  ["Waylaid Crate: Journeyman Ore"]  = C(10, 10, true,  B("Silver Ore", 2775, 10), B("Iron Ore", 2772, 20)),
  ["Waylaid Crate: Expert Ore"]      = C(20, 15, true,  B("Gold Ore", 2776, 10), B("Mithril Ore", 3858, 20)),
  ["Waylaid Crate: Artisan Ore"]     = C(35, 20, false, B("Truesilver Ore", 7911, 10), B("Thorium Ore", 10620, 20), B("Dark Iron Ore", 11370, 20)),
  ["Waylaid Crate: Apprentice Textiles"] = C(10, 5,  true,  B("Linen Cloth", 2589, 40), B("Light Leather", 2318, 20)),
  ["Waylaid Crate: Journeyman Textiles"] = C(10, 10, true,  B("Wool Cloth", 2592, 20), B("Silk Cloth", 4306, 40), B("Medium Leather", 2319, 20)),
  ["Waylaid Crate: Expert Textiles"]     = C(20, 15, true,  B("Mageweave Cloth", 4338, 40), B("Heavy Leather", 4234, 20)),
  ["Waylaid Crate: Artisan Textiles"]    = C(35, 20, false, B("Runecloth", 14047, 40), B("Thick Leather", 4304, 20), B("Rugged Leather", 8170, 20)),
  ["Waylaid Crate: Apprentice Curiosities"] = C(10, 5,  true,  B("Strange Dust", 10940, 20), B("Greater Magic Essence", 10939, 4), B("Small Glimmering Shard", 10978, 6), B("Large Glimmering Shard", 11084, 2)),
  ["Waylaid Crate: Journeyman Curiosities"] = C(10, 10, true,  B("Soul Dust", 11083, 20), B("Greater Astral Essence", 11082, 4), B("Small Glowing Shard", 11138, 6), B("Large Glowing Shard", 11139, 2)),
  ["Waylaid Crate: Expert Curiosities"]     = C(20, 15, true,  B("Vision Dust", 11137, 20), B("Greater Mystic Essence", 11135, 4), B("Small Radiant Shard", 11177, 6), B("Large Radiant Shard", 11178, 2)),
  ["Waylaid Crate: Artisan Curiosities"]    = C(35, 20, false, B("Dream Dust", 11176, 20), B("Greater Nether Essence", 11175, 4), B("Small Brilliant Shard", 14343, 6), B("Large Brilliant Shard", 14344, 2)),
}

-- every bundle's item named, before the game has loaded it (Craftwright's ItemName)
for _, def in pairs(O.CRATES) do for _, b in ipairs(def.bundles) do CW.NAMES[b.id] = CW.NAMES[b.id] or b.item end end

local function WritWants(name) return type(name) == "string" and name:match("^Craftsman's Writ: (.+)$") or nil end
local function Sealed(name) return type(name) == "string" and name:find("^Sealed .*Writ") ~= nil end
O.WritWants, O.Sealed = WritWants, Sealed

---------------------------------------------------------------------------------------------------------------------
-- Your bags

-- The game's name for an item, or nil while it hasn't loaded (Craftwright's ItemName says "Item 123" then).
local function NameOf(id, link)
  local n = type(link) == "string" and link:match("%[(.-)%]")
  if n then return n end
  n = CW.ItemName(id)
  if n and not n:find("^Item %d+$") then return n end
  return nil
end

-- What's in your bags (not the bank): count[id], the slots of each id { bag, slot, count }, and the crates, writs
-- and sealed writs by name: { name, id, bag, slot }.
function O.Bags()
  local out = { count = {}, slots = {}, crates = {}, writs = {}, sealed = {} }
  local Ct = C_Container
  if not (Ct and Ct.GetContainerNumSlots and Ct.GetContainerItemInfo) then return out end
  for bag = 0, (rawget(_G, "NUM_BAG_SLOTS") or 4) do
    for slot = 1, (Ct.GetContainerNumSlots(bag) or 0) do
      local info = Ct.GetContainerItemInfo(bag, slot)
      local id = info and info.itemID
      if id then
        local n = info.stackCount or 1
        out.count[id] = (out.count[id] or 0) + n
        out.slots[id] = out.slots[id] or {}
        table.insert(out.slots[id], { bag = bag, slot = slot, count = n })
        local name = NameOf(id, info.hyperlink)
        local at = { name = name, id = id, bag = bag, slot = slot }
        if name and O.CRATES[name] then for _ = 1, n do out.crates[#out.crates + 1] = at end
        elseif WritWants(name) then for _ = 1, n do out.writs[#out.writs + 1] = at end
        elseif Sealed(name) then out.sealed[#out.sealed + 1] = at end
      end
    end
  end
  return out
end

---------------------------------------------------------------------------------------------------------------------
-- The cheapest way

-- A recipe of yours that makes an item, the cheapest by its materials bought: { spell, skill, each (an item), makes,
-- reagents = { id, n, id, n } }, or nil when you know none (a guildmate's doesn't count: you're the one filling it).
function O.MyRecipe(id)
  local K = CW.Book and CW.Book.Known
  local P = CW.Profit
  if not (K and K.Makers and K.Recipe and P and P.Crafters and P.BuyPrice) then return nil end
  local me
  for _, c in ipairs(P.Crafters("me")) do if c.me then me = c break end end   -- yours only: the guild's list isn't built
  if not (me and me.known) then return nil end
  local best
  for _, sp in ipairs(K.Makers(id)) do
    local r = me.known[sp] and K.Recipe(sp)
    local cost = r and r.reagents and #r.reagents > 0 and 0 or nil
    for i = 1, cost and #r.reagents or 0, 2 do
      local each = P.BuyPrice(r.reagents[i])
      if not each then cost = nil break end
      cost = cost + each * r.reagents[i + 1]
    end
    if cost then
      local makes = math.max(1, r.makes or 1)
      if not best or cost / makes < best.each then
        best = { spell = sp, skill = r.skill, each = cost / makes, makes = makes, reagents = r.reagents }
      end
    end
  end
  return best
end

-- What `n` more of an item cost the cheapest way you can get them: { cost, how ("ah", "vendor", "craft"), recipe },
-- or nil with no price. Buying is Craftwright's own figure (the auction house's listings, or a vendor's price);
-- crafting is a recipe of yours, its materials bought. With fewer than `n` listed (BuyCost's second answer; nil is
-- not known, taken as enough) the buy doesn't cover it: { how = "ah", few = true, listed, cost (of those listed
-- only) }, the last resort, behind a craft and behind anything that is covered.
function O.Cost(id, n)
  if n <= 0 then return { cost = 0, how = "have" } end
  local best
  local cost, listed
  if CW.BuyCost then cost, listed = CW.BuyCost(id, n) end
  local few = listed ~= nil and listed < n
  if cost then best = { cost = cost, how = CW.Vendor(id) and "vendor" or "ah", few = few or nil, listed = few and listed or nil } end
  local rc = O.MyRecipe(id)
  if rc then
    local crafts = math.ceil(n / rc.makes)
    local c = rc.each * rc.makes * crafts
    if not best or best.few or c < best.cost then best = { cost = c, how = "craft", recipe = rc, crafts = crafts } end
  end
  return best
end

-- What's kept for this character alone (CraftwrightDB is the whole account's): DB[key][CW.Char()]. An older copy
-- kept one for the account (orderFill = { crate, id, placed }, writDone[title] = when): that's passed over, and
-- dropped on the next write. Core's FoldNames moves both when Marketwright learns this character's full name.
local function Mine(key, set)
  local d = DB()
  if not d then return nil end
  local all = d[key]
  if type(all) ~= "table" or all.crate ~= nil then
    if set == nil then return nil end
    all = {}
    d[key] = all
  end
  local who = CW.Char()
  if set ~= nil then
    all[who] = set or nil
    if not next(all) then d[key] = nil end
    return set or nil
  end
  local v = all[who]
  return type(v) == "table" and v or nil
end
for _, key in ipairs({ "writDone", "orderFill" }) do
  local has = false
  for _, k in ipairs(CW.BY_CHAR or {}) do if k == key then has = true end end
  if CW.BY_CHAR and not has then CW.BY_CHAR[#CW.BY_CHAR + 1] = key end
end

-- The item a writ's quest or item is for, from its title: its number. Marketwright's list by the writ's wording,
-- else by the item's own name (the two don't always agree: Marketwright/Writs.lua). nil when it's not on the list.
local function WritItem(title)
  local want = WritWants(title)
  local mw = MW()
  local W = mw and mw.Writs
  if not (want and W and W.ITEM) then return nil end
  if W.ITEM[want] then return W.ITEM[want] end
  for _, e in ipairs(W.LIST or {}) do
    if CW.ItemName(e[2]) == want then return e[2] end
  end
  return nil
end

-- A writ handed in by this character: when it can be done again (server time), or nil. Each writ once a day, till
-- the daily reset. Kept under the number of the item it wants (`id`, or found from the title), so a quest worded
-- otherwise than its writ is the same writ; under the title when it's not on Marketwright's list.
function O.DoneUntil(title, id)
  local mine = Mine("writDone")
  local t = mine and mine[id or WritItem(title) or title]
  if type(t) == "number" and t > (GetServerTime and GetServerTime() or time()) then return t end
  return nil
end

-- A writ's quest in your log now: by its title, or a quest for the same item (`id`) worded otherwise.
function O.Accepted(title, id)
  local Q = C_QuestLog
  if not (Q and Q.GetNumQuestLogEntries and Q.GetInfo) then return false end
  local ok, n = pcall(Q.GetNumQuestLogEntries)
  for i = 1, (ok and tonumber(n) or 0) do
    local ok2, info = pcall(Q.GetInfo, i)
    if ok2 and info and not info.isHeader then
      if info.title == title then return true end
      if id and info.title ~= nil and WritItem(info.title) == id then return true end
    end
  end
  return false
end

-- The item a writ wants: its number (Marketwright's list of writs, by the writ's number), how many (1 each), its name.
local function Wanted(at)
  local mw = MW()
  local W = mw and mw.Writs
  local want = WritWants(at.name)
  local id
  if W and W.Wants then
    local w, i = W.Wants(at.id)
    want, id = w or want, i
  end
  if not id and W and W.ITEM then id = W.ITEM[want] end
  return id, (W and W.EACH) or 1, want
end

-- What you hold of an item, anywhere you can take it from (bags, bank, mailbox: Craftwright's Held), and in your bags.
local function Have(id, bags)
  local inBags = bags.count[id] or 0
  if not CW.Held then return inBags, inBags end
  local b, bank, mail = CW.Held(id)
  return math.max(inBags, (b or 0) + (bank or 0) + (mail or 0)), inBags
end

-- The bundle for a crate: one you hold, else the cheapest to get. `work` is what you hold not yet given to another
-- row. A crate part filled (this character's orderFill) stays with the bundle it started on. A bundle the auction
-- house can't cover (fewer listed than are short) comes after every one that can be got, whatever those few cost;
-- one with no price at all comes last.
local function Choose(def, work, part)
  local best
  for _, b in ipairs(def.bundles) do
    if not part or part.id == b.id then
      local need = math.max(0, b.qty - (part and part.placed or 0))
      local short = math.max(0, need - (work[b.id] or 0))
      local c = O.Cost(b.id, short)   -- nothing short costs nothing, so a bundle you hold comes first
      local cost = c and c.cost or math.huge
      local rank = (not c and 2) or (c.few and 1) or 0
      if not best or rank < best.rank or (rank == best.rank and cost < best.cost) then
        best = { b = b, need = need, short = short, cost = cost, c = c, rank = rank }
      end
    end
  end
  return best
end

-- { rows, buys, bags }. A row: { kind ("crate", "writ"), name, at (its bag slot), id (what goes in), item (its name),
-- qty (to put in), short (to get), cost (of the short, the cheapest way; nil with no price, or with too few listed:
-- few), how ("ah", "vendor", "craft"; nil with no price), recipe and crafts (how = "craft"), favor, part (a crate
-- part filled), done (a writ handed in today), accepted, away (of qty, how many aren't in your bags though you hold
-- them: bank or mailbox) }. buys: { [id] = n } to buy at the auction house: what's short (priced or not: the list
-- there searches for it), or a craft's materials.
-- reserve: { [id] = n } of what you hold that's spoken for already (the route's materials, on the auction house list).
function O.Plan(bags, reserve)
  bags = bags or O.Bags()
  local work, seen = {}, {}
  local function Avail(id)
    if not seen[id] then
      seen[id] = true
      work[id] = math.max(0, Have(id, bags) - (reserve and reserve[id] or 0))
    end
    return work[id]
  end
  local rows, buys = {}, {}
  local function Buy(id, n)
    if n <= 0 then return end
    if CW.Vendor(id) then return end   -- a vendor's: bought there (the row says so)
    buys[id] = (buys[id] or 0) + n
  end
  -- the row's item, taken from what you hold; what's short bought, or crafted from materials you hold or buy
  local function Take(row, c)
    local id = row.id
    Avail(id)
    work[id] = math.max(0, work[id] - (row.qty - row.short))
    if row.short <= 0 then
      if not row.done then
        local away = math.min(row.qty, row.qty - (bags.count[id] or 0))
        if away > 0 then row.away = away end
      end
      return
    end
    -- no price (never seen listed, none listed now): on the list all the same, so a search there prices it
    if not c or c.how == "ah" then Buy(id, row.short)
    elseif c.how == "craft" then
      local r = c.recipe
      for i = 1, #r.reagents, 2 do
        local m, per = r.reagents[i], r.reagents[i + 1] * c.crafts
        local short = math.max(0, per - Avail(m))
        work[m] = math.max(0, work[m] - per)
        Buy(m, short)
      end
    end
  end
  local part = Mine("orderFill")
  local partUsed = false
  for _, at in ipairs(bags.crates) do
    local def = O.CRATES[at.name]
    local p = (part and part.crate == at.name and not partUsed) and part or nil
    if p then partUsed = true end
    for _, b in ipairs(def.bundles) do Avail(b.id) end
    local best = Choose(def, work, p) or (p and Choose(def, work, nil))
    if best then
      local row = { kind = "crate", name = at.name, at = at, id = best.b.id, item = best.b.item, qty = best.need,
                    full = best.b.qty, short = best.short,
                    cost = (best.cost < math.huge and not (best.c and best.c.few)) and best.cost or nil,
                    how = best.c and best.c.how, recipe = best.c and best.c.recipe, crafts = best.c and best.c.crafts,
                    few = best.c and best.c.few or nil, favor = def.favor, part = p ~= nil }
      Take(row, best.c)
      rows[#rows + 1] = row
    end
  end
  for _, at in ipairs(bags.writs) do
    local id, qty, want = Wanted(at)
    local done = O.DoneUntil(at.name, id)
    local row = { kind = "writ", name = at.name, at = at, id = id, item = want, qty = qty, short = 0,
                  done = done ~= nil, accepted = O.Accepted(at.name, id) }
    if not done and id then
      row.short = math.max(0, qty - Avail(id))
      local c = O.Cost(id, row.short)
      row.cost, row.how = c and not c.few and c.cost or nil, c and c.how
      row.recipe, row.crafts, row.few = c and c.recipe, c and c.crafts, c and c.few or nil
      Take(row, c)
    end
    rows[#rows + 1] = row
  end
  return rows, buys, bags
end

-- What to buy at the auction house, for Craftwright's list there: { { id, n, name, head } }, crates first, each
-- under "For your crates" or "For your writs". reserve: what you hold that the route needs (see Plan).
function O.Buys(reserve)
  local rows, buys = O.Plan(nil, reserve)
  local out, done = {}, {}
  local function Add(id, head, name)
    if buys[id] and not done[id] then
      done[id] = true
      out[#out + 1] = { id = id, n = buys[id], name = name, head = head }
    end
  end
  for _, r in ipairs(rows) do
    local head = r.kind == "crate" and "For your crates" or "For your writs"
    if r.id then Add(r.id, head, r.item) end
    if r.recipe then
      for i = 1, #r.recipe.reagents, 2 do Add(r.recipe.reagents[i], head) end
    end
  end
  return out
end

---------------------------------------------------------------------------------------------------------------------
-- One press a step

local USE = "/use [nocombat] %d %d"

local function ProfOpen(skill)
  local S = CW.S
  return S and S.ctx and S.ctx.prof and S.openSkill == skill or false
end

-- The next press: a crate you can fill (the crate, then a stack of what goes in); a writ's item to craft, its
-- materials in your bags; a Sealed Writ to open; a writ to accept. nil when there's nothing to press for. A crate part
-- filled goes first. Buying is on Craftwright's own list at the auction house. Every use line is [nocombat]: the
-- macro names bag slots and can't be changed in a fight, so a press then does nothing rather than use whatever has
-- moved into those slots.
function O.Next(rows, bags)
  if not rows then
    local _
    rows, _, bags = O.Plan()
  end
  local ready = {}
  for _, r in ipairs(rows) do
    if r.kind == "crate" and r.short == 0 then ready[#ready + 1] = r end
  end
  table.sort(ready, function(a, b) if a.part ~= b.part then return a.part end return (a.favor or 0) > (b.favor or 0) end)
  for _, r in ipairs(ready) do
    local stacks = bags.slots[r.id] or {}
    if #stacks > 0 then
      -- the smallest stack that holds what goes in, else the biggest
      table.sort(stacks, function(a, b) return a.count > b.count end)
      local pick = stacks[1]
      for _, s in ipairs(stacks) do if s.count >= r.qty then pick = s end end
      return { kind = "fill", row = r, stack = pick, label = "Fill " .. r.name:gsub("^Waylaid Crate: ", ""),
               sub = math.min(pick.count, r.qty) .. " " .. r.item .. " of " .. r.qty,
               macro = (USE .. "\n" .. USE):format(r.at.bag, r.at.slot, pick.bag, pick.slot) }
    end
  end
  -- a craft, its materials in your bags
  for _, r in ipairs(rows) do
    local rc = r.how == "craft" and not r.done and r.recipe
    if rc then
      local can = true
      for i = 1, #rc.reagents, 2 do
        if (bags.count[rc.reagents[i]] or 0) < rc.reagents[i + 1] * r.crafts then can = false end
      end
      if can then
        local label = "Craft " .. (r.crafts > 1 and (r.crafts .. " ") or "") .. r.item
        if ProfOpen(rc.skill) then
          return { kind = "craft", row = r, label = label, run = function() CW.Craft(rc.spell, r.crafts) end }
        end
        return { kind = "craft", row = r, label = label, sub = "Opens " .. (rc.skill or "the profession"),
                 run = function() CW.OpenProfession(rc.skill) end }
      end
    end
  end
  local s = bags.sealed[1]
  if s then return { kind = "open", label = "Open " .. s.name, macro = USE:format(s.bag, s.slot) } end
  for _, r in ipairs(rows) do
    if r.kind == "writ" and not r.done and not r.accepted then
      return { kind = "accept", row = r, label = "Accept " .. (r.item or r.name), macro = USE:format(r.at.bag, r.at.slot) }
    end
  end
  return nil
end

-- After a Fill press: how many of the stack left your bags. A crate takes a bundle in stacks, so one part filled is
-- kept for this character (DB.orderFill[CW.Char()] = { crate, id, placed }) until it's full or gone.
function O.Filled(crate, id, full, before)
  local d = DB()
  if not d then return 0 end
  local used = before - (CW.Count and CW.Count(id) or 0)
  if used <= 0 then return 0 end
  local p = Mine("orderFill")
  if p and p.crate == crate and p.id == id then p.placed = (p.placed or 0) + used
  else p = Mine("orderFill", { crate = crate, id = id, placed = used }) end
  if p.placed >= full then Mine("orderFill", false) end
  CW.Log("orders: %d x %d into %s", used, id, crate)
  return used
end

-- A crate of this character's part filled that's gone from its bags (handed in, sold) is forgotten. Another
-- character's is left alone.
function O.Forget(bags)
  local p = Mine("orderFill")
  if not p then return end
  for _, at in ipairs((bags or O.Bags()).crates) do if at.name == p.crate then return end end
  Mine("orderFill", false)
end

-- A Fill press, once for each press of yours. The game runs the button's PostClick for the press and again for the
-- release (it's registered for both), and the stack leaves your bags a moment later, so: one count, 1.5 seconds
-- after the last press, of what left since before the first. A press for another crate or item counts the one
-- waiting first.
local pending
local function Settle()
  local p = pending
  pending = nil
  if p then O.Filled(p.crate, p.id, p.full, p.before) end
end
function O.Pressed(row)
  if pending and (pending.crate ~= row.name or pending.id ~= row.id) then Settle() end
  pending = pending or { crate = row.name, id = row.id, full = row.full, before = CW.Count and CW.Count(row.id) or 0 }
  local mine = {}
  pending.token = mine
  C_Timer.After(1.5, function()
    if not (pending and pending.token == mine) then return end   -- a later press counts it
    Settle()
    O.Update()
  end)
end

---------------------------------------------------------------------------------------------------------------------
-- Writs' quests: accepted, completed and handed in for you (auto, on unless CraftwrightDB.ordersAuto is false)

function O.Auto()
  if CW.On and not CW.On() then return false end   -- /craft off: nothing runs on its own
  local d = DB()
  return not (d and d.ordersAuto == false)
end

-- The writ whose reward window was last open (its title, and its quest's number when the game gives it): what a
-- hand-in is taken for when the quest's title can't be read once it has left the log.
local lastTitle, lastID
local function Title() local ok, t = pcall(GetTitleText) return ok and t or nil end

O.events = {
  -- you used a writ: its quest
  QUEST_DETAIL = function()
    local t = Title()
    if O.Auto() and WritWants(t) and AcceptQuest then AcceptQuest() CW.Log("orders: accepted %s", t) end
  end,
  -- at its customer, with the item
  QUEST_PROGRESS = function()
    local t = Title()
    if O.Auto() and WritWants(t) and IsQuestCompletable and IsQuestCompletable() and CompleteQuest then CompleteQuest() end
  end,
  -- the reward: taken when there's none to choose
  QUEST_COMPLETE = function()
    local t = Title()
    lastTitle, lastID = nil, nil   -- another quest's reward window: the writ's wasn't taken
    if not (WritWants(t) and GetQuestReward) then return end
    lastTitle = t
    local okI, qid = pcall(function() return GetQuestID and GetQuestID() end)
    lastID = okI and tonumber(qid) and tonumber(qid) > 0 and tonumber(qid) or nil
    local choices = GetNumQuestChoices and GetNumQuestChoices() or 0
    if O.Auto() and choices <= 1 then GetQuestReward(choices) end
  end,
  -- talking to a customer: a writ ready to hand in is picked
  GOSSIP_SHOW = function()
    local G = C_GossipInfo
    if not (O.Auto() and G and G.GetActiveQuests and G.SelectActiveQuest) then return end
    for _, q in ipairs(G.GetActiveQuests() or {}) do
      if q.isComplete and WritWants(q.title) then G.SelectActiveQuest(q.questID) return end
    end
  end,
  QUEST_GREETING = function()
    if not (O.Auto() and GetNumActiveQuests and GetActiveTitle and SelectActiveQuest) then return end
    for i = 1, GetNumActiveQuests() do
      local t, done = GetActiveTitle(i)
      if WritWants(t) and done then SelectActiveQuest(i) return end
    end
  end,
  -- handed in: done till the daily reset, for this character (kept with Craftwright off too: it's your hand-in).
  -- A title that can't be read is taken for the writ whose reward window was open, and only then: a quest known to
  -- be another, or with another number, isn't the writ.
  QUEST_TURNED_IN = function(questID)
    local t
    if C_QuestLog and C_QuestLog.GetTitleForQuestID then
      local ok, v = pcall(C_QuestLog.GetTitleForQuestID, questID)
      if ok and type(v) == "string" and v ~= "" then t = v end
    end
    if t == nil and lastTitle and (lastID == nil or lastID == questID) then t = lastTitle end
    lastTitle, lastID = nil, nil
    if not WritWants(t) then return end
    if not DB() then return end
    local now = GetServerTime and GetServerTime() or time()
    local left = GetQuestResetTime and GetQuestResetTime() or 86400
    local mine = Mine("writDone") or Mine("writDone", {})
    for k, v in pairs(mine) do if type(v) ~= "number" or v <= now then mine[k] = nil end end   -- past the reset
    local all = DB().writDone
    for k, v in pairs(all) do if type(v) ~= "table" then all[k] = nil end end   -- an older copy's, for the account
    mine[WritItem(t) or t] = now + left
    CW.Log("orders: handed in %s", t)
  end,
}

local ev = CreateFrame("Frame")
for e in pairs(O.events) do ev:RegisterEvent(e) end
ev:RegisterEvent("BAG_UPDATE_DELAYED")
-- the press can't be redrawn in combat (O.Update): its label says so going in, and it's redrawn coming out
ev:RegisterEvent("PLAYER_REGEN_DISABLED")
ev:RegisterEvent("PLAYER_REGEN_ENABLED")
ev:SetScript("OnEvent", function(_, e, ...)
  if e == "PLAYER_REGEN_DISABLED" then
    if O.Fight then O.Fight() end
    return
  end
  if O.events[e] then
    local ok, err = pcall(O.events[e], ...)
    if not ok then CW.Log("orders %s: %s", e, tostring(err)) end
  end
  if e == "PLAYER_REGEN_ENABLED" and InCombatLockdown and InCombatLockdown() then
    C_Timer.After(0, function() if O.Update then O.Update() end end)   -- still locked as the event runs
  end
  if O.Update then O.Update() end
end)

---------------------------------------------------------------------------------------------------------------------
-- The panel: what's in your bags, what to buy, and one button for the next press. It shows itself while you carry a
-- crate or a writ (unless hidden: CraftwrightDB.ordersHidden; /craft orders brings it back).

local Kit = Marketwright and Marketwright.Kit
local pf

local function Money(c) return CW.Money(math.floor(c + 0.5)) end

-- The panel's lines: a title ("2 crates, 1 writ"), what to get and where, and what's done today.
-- "Auction house: 8 Thorium Bar, est. 4s" / "Auction house: 3 items, est. 9s 20c" / "Vendor: 1 item" / "Craft: 1" /
-- "Bank or mail: 12 Thorium Bar" (held, not in your bags). "est." only when every item is priced for all of it.
function O.Lines(rows, buys)
  local crates, writs, done = 0, 0, 0
  for _, r in ipairs(rows) do
    if r.kind == "crate" then crates = crates + 1 else writs = writs + 1 end
    if r.done then done = done + 1 end
  end
  local parts = {}
  if crates > 0 then parts[#parts + 1] = crates .. (crates == 1 and " crate" or " crates") end
  if writs > 0 then parts[#parts + 1] = writs .. (writs == 1 and " writ" or " writs") end
  local title = #parts > 0 and table.concat(parts, ", ") or "Crates and writs"
  local ah, one, total, priced = 0, nil, 0, true
  for id, n in pairs(buys or {}) do
    ah = ah + 1
    one = n .. " " .. CW.ItemName(id)
    local c, listed
    if CW.BuyCost then c, listed = CW.BuyCost(id, n) end
    if c and not (listed and listed < n) then total = total + c else priced = false end
  end
  local vendor, craft, away, awayOne = 0, 0, 0, nil
  for _, r in ipairs(rows) do
    if (r.short or 0) > 0 and not r.done then
      if r.how == "vendor" then vendor = vendor + 1 elseif r.how == "craft" then craft = craft + 1 end
    end
    if r.away then
      away = away + 1
      awayOne = r.away .. " " .. (r.item or CW.ItemName(r.id))
    end
  end
  local get = {}
  if ah > 0 then
    get[#get + 1] = "Auction house: " .. (ah == 1 and one or (ah .. " items"))
      .. ((priced and total > 0) and (", est. " .. Money(total)) or "")
  end
  if vendor > 0 then get[#get + 1] = "Vendor: " .. vendor .. (vendor == 1 and " item" or " items") end
  if craft > 0 then get[#get + 1] = "Craft: " .. craft end
  if away > 0 then get[#get + 1] = "Bank or mail: " .. (away == 1 and awayOne or (away .. " items")) end
  local line = #get > 0 and table.concat(get, ". ") or "Nothing to get."
  return title, line, done > 0 and (done .. " done today.") or nil
end

-- The panel's tooltip: a line a row. "Artisan Ingots | 20 Thorium Bar, 8 to buy".
function O.TipLines(rows)
  local out = {}
  for _, r in ipairs(rows) do
    local left = r.kind == "crate" and r.name:gsub("^Waylaid Crate: ", "") or (r.item or r.name)
    local right
    if r.done then right = "Done today"
    elseif r.kind == "crate" then
      right = r.qty .. " " .. r.item
      if r.short > 0 then
        right = right .. ", " .. r.short .. (r.how == "craft" and " to craft" or r.how == "vendor" and " from a vendor" or " to buy")
      end
    elseif not r.id then right = "Not on the writ list"
    elseif r.short > 0 then
      right = r.how == "craft" and "Craft it" or r.how == "vendor" and "From a vendor" or r.how == "ah" and "Buy it" or "No price"
      if r.cost then right = right .. ", " .. Money(r.cost) end
    else right = r.accepted and "Held, accepted" or "Held" end
    out[#out + 1] = { left, right }
  end
  return out
end

local function Build()
  if not Kit then return end
  local T = Kit.T
  pf = CreateFrame("Frame", "CraftwrightOrders", UIParent)
  pf:SetSize(300, 104)
  pf:SetFrameStrata("HIGH")
  pf:SetClampedToScreen(true)
  pf:SetMovable(true)
  pf:EnableMouse(true)
  pf:RegisterForDrag("LeftButton")
  pf:SetScript("OnDragStart", pf.StartMoving)
  pf:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local p, _, rp, x, y = self:GetPoint()
    if DB() then DB().ordersPos = { p, rp, x, y } end
  end)
  local pos = DB() and DB().ordersPos
  if pos then pf:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4]) else pf:SetPoint("TOP", UIParent, "TOP", 0, -140) end
  Kit.Fill(pf, "BACKGROUND", T.bg)
  Kit.Border(pf, T.line)
  pf.title = Kit.Text(pf, "GameFontHighlight", 250, "LEFT", T.text)
  pf.title:SetPoint("TOPLEFT", 10, -9)
  pf.buy = Kit.Text(pf, "GameFontHighlightSmall", 280, "LEFT", T.dim)
  pf.buy:SetPoint("TOPLEFT", 10, -30)
  pf.wait = Kit.Text(pf, "GameFontHighlightSmall", 280, "LEFT", T.faint)
  pf.wait:SetPoint("TOPLEFT", 10, -45)
  local close = Kit.Glyph(pf, "close")
  close:SetPoint("TOPRIGHT", -6, -6)
  close.tip = "Hide (/craft orders shows it)"
  close:SetScript("OnClick", function() if DB() then DB().ordersHidden = true end pf:Hide() end)
  pf:SetScript("OnEnter", function(self)
    if not GameTooltip then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine("Crates and writs")
    for _, l in ipairs(O.TipLines(self.rows or {})) do GameTooltip:AddDoubleLine(l[1], l[2], 1, 1, 1, 0.8, 0.8, 0.8) end
    GameTooltip:Show()
  end)
  pf:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  -- the press: the game's secure macro button (using items needs it), over a Kit button that shows the label
  pf.show = Kit.Button(pf, 280, 26, "")
  pf.show:SetPoint("BOTTOM", 0, 10)
  pf.show:SetScript("OnClick", function(self)
    local nx = self.next
    if nx and nx.run then nx.run() C_Timer.After(0.5, O.Update) end
  end)
  local b = CreateFrame("Button", "CraftwrightOrdersButton", pf, "SecureActionButtonTemplate")
  b:SetAllPoints(pf.show)
  b:RegisterForClicks("AnyUp", "AnyDown")
  b:SetAttribute("type", "macro")
  b:HookScript("PostClick", function(self)
    local nx = self.next
    if nx and nx.kind == "fill" then O.Pressed(nx.row) end
  end)
  pf.press = b
end

-- Draw the panel again from your bags (not in combat: the press's macro can't change then).
function O.Update()
  if InCombatLockdown and InCombatLockdown() then return end
  local d = DB()
  if not (d and CW.ready) then return end
  -- off or hidden: no plan on every bag change, only a crate part filled looked for while one is kept
  if (CW.On and not CW.On()) or d.ordersHidden then
    if pf then pf:Hide() end
    if Mine("orderFill") then O.Forget() end
    return
  end
  local rows, buys, bags = O.Plan()
  O.Forget(bags)
  local nx = O.Next(rows, bags)
  if #rows == 0 and not nx then if pf then pf:Hide() end return end
  if not pf then Build() end
  if not pf then return end
  local title, buy, wait = O.Lines(rows, buys)
  Kit.Fit(pf.title, title)
  Kit.Fit(pf.buy, buy)
  Kit.Fit(pf.wait, wait or "")
  pf.rows = rows
  pf.press.next = nx
  pf.press:SetAttribute("macrotext", nx and nx.macro or "")
  pf.show.next = nx
  pf.show:SetLabel(nx and nx.label or "Nothing to press for")
  pf.show:SetOn(nx ~= nil)
  -- a craft is Craftwright's own press; using an item is the game's secure one, over it
  pf.press:SetShown(nx ~= nil and nx.macro ~= nil)
  pf:Show()
end

-- Going into combat: the press does nothing till it's over (its use lines are [nocombat]), and says so.
function O.Fight()
  if pf and pf:IsShown() and pf.press:IsShown() then pf.show:SetLabel("After combat") end
end

function O.Show()
  local d = DB()
  if d then d.ordersHidden = nil end
  if CW.On and not CW.On() then CW.Msg(CW.OFF_SAY or "Craftwright is off. /craft on to turn it on.", "warn") return end
  O.Update()
  if not pf or not pf:IsShown() then CW.Msg("No crates or writs in your bags.", "warn") end
end
