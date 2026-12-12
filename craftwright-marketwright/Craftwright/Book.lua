-- Craftwright's own book of recipes: every recipe, what it makes, its materials, the skill it's learned at and where it
-- turns yellow and grey, and the recipe items that teach it. From WoW Forever's own game data (Data.lua, written by
-- tools/build_recipes.py from the client's tables); what the game says live counts over it (CW.WithGame).
-- It took Hammerprice Crafting's place. The owner, 6 Dec 2026: "it's time to completely break from hammerprice ... i
-- dont even want it installed anymore honestly ... build anything we need as a dependency and prepare for it to be
-- retired".
--
-- The same calls Craftwright made of Hammerprice Crafting, so the plan and the window didn't change:
--   Book.Known     Recipe(spell), Recipes(skill), Skills(), Display(r), DifficultyAt(spell, rank), Professions()
--   Book.Profession.Open()   the profession window of yours that's open: skill, info
--   Book.Plan      Value(id), Vendor(id), Source(id)
--   Book.Level     Learners(skill), Chance(spell, rank), LearnAt(spell), Source(spell)
--   Book.Trainer   Get(spell), Cost(spell), Rank(spell)   (what trainers you've visited listed)
--   Book.OnReady(fn)
-- And what Craftwright took from Hammerprice itself:
--   Book.SkillLine(name), Book.ICONS, Book.Cooldowns, Book.Auto, Book.Trainers(), Book.Characters()
local _, CW = ...
local B = {}
CW.Book = B

local function DB() return CW.DB and CW.DB() end

local function Data() return CW.DATA or {} end

---------------------------------------------------------------------------------------------------------------------
-- The data, read once. A recipe: "spell,item,min,max,rank,yellow,grey,id:n;id:n" (item 0 for an enchant, rank 0 when
-- the game data doesn't say).

local recipes, bySkill, skills, makers
local function Parse()
  if recipes and next(recipes) then return end
  recipes, bySkill, skills = {}, {}, {}
  for skill, list in pairs(Data().recipes or {}) do
    local out = {}
    for _, line in ipairs(list) do
      local spell, item, min, max, rank, yellow, grey, mats = line:match("^(%d+),(%d+),(%d+),(%d+),(%d+),(%d+),(%d+),?(.*)$")
      spell = tonumber(spell)
      if spell then
        local reagents = {}
        for id, n in (mats or ""):gmatch("(%d+):(%d+)") do
          reagents[#reagents + 1] = tonumber(id)
          reagents[#reagents + 1] = tonumber(n)
        end
        min, max = tonumber(min), tonumber(max)
        local r = { spell = spell, skill = skill, item = tonumber(item) > 0 and tonumber(item) or nil,
                    makes = (min + max) / 2, makesMin = min, makesMax = max, reagents = reagents,
                    rank = tonumber(rank) > 0 and tonumber(rank) or nil,
                    yellow = tonumber(yellow) > 0 and tonumber(yellow) or nil, grey = tonumber(grey) > 0 and tonumber(grey) or nil }
        recipes[spell] = r
        out[#out + 1] = r
      end
    end
    table.sort(out, function(a, b) return a.spell < b.spell end)
    bySkill[skill] = out
    skills[#skills + 1] = skill
  end
  table.sort(skills)
end

-- for tests: read the data again
function B.Reset()
  recipes, bySkill, skills, makers = nil, nil, nil, nil
  B.known = {}
  if B.Trainer then B.Trainer.Changed() end
  B.Load()
end

---------------------------------------------------------------------------------------------------------------------
-- What Craftwright took from Hammerprice itself

-- B.LINES: profession names by skill line, the game's own and WoW Forever's for the same professions.
-- B.ICONS: a profession's icon, for one you don't have (GetProfessionInfo says it for yours).
-- B.Auto: recipes learned with the profession, { [spell] = true }.
-- B.Cooldowns: crafts on a cooldown of their own (transmutes, Mooncloth, the Salt Shaker):
--   { [name] = { skill, spells = { [spell] = seconds } } }
function B.Load()
  local d = Data()
  B.LINES, B.ICONS, B.Cooldowns, B.Auto = d.lines or {}, d.icons or {}, d.cooldowns or {}, {}
  for sp in (d.auto or ""):gmatch("%d+") do B.Auto[tonumber(sp)] = true end
end
B.Load()

function B.SkillLine(name)
  local best
  for line, n in pairs(B.LINES) do if n == name and (not best or line < best) then best = line end end
  return best
end

---------------------------------------------------------------------------------------------------------------------
-- Known

B.Known = {}
local Known = B.Known

function Known.Recipe(spell) Parse() return recipes[spell] end
function Known.Recipes(skill) Parse() return bySkill[skill] or {} end
function Known.Skills() Parse() return skills end

-- name, link, quality, icon
function Known.Display(r)
  if not r then return nil end
  if r.item then
    local GI = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local name, link, quality, _, _, _, _, _, _, icon = GI(r.item)
    if not name and C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, r.item) end
    if not icon then icon = (C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(r.item)) or (GetItemIcon and GetItemIcon(r.item)) end
    return name or ("item " .. r.item), link, quality, icon
  end
  local name = (C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(r.spell)) or (GetSpellInfo and GetSpellInfo(r.spell))
  local icon = (C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(r.spell)) or B.ICONS[r.skill]
  return name or ("spell " .. r.spell), nil, nil, icon
end

-- How a recipe looks at a skill: "optimal" (orange) below yellow, "medium" (yellow) below green, "easy" (green) below
-- grey, then "trivial". Green is halfway from yellow to grey, as the game draws it.
function Known.DifficultyAt(spell, rank)
  local r = Known.Recipe(spell)
  if not (r and r.yellow and r.grey and rank) then return nil end
  if rank < r.yellow then return "optimal" end
  if rank < math.floor((r.yellow + r.grey) / 2) then return "medium" end
  if rank < r.grey then return "easy" end
  return "trivial"
end

---------------------------------------------------------------------------------------------------------------------
-- Your characters. This one is read from the game; the others are as they were when last played (kept by
-- Craftwright: DB.charInfo, by character; and Marketwright's record of what each can make).

-- This character's professions: { [skill] = { rank, max } }.
function B.MyProfessions()
  local out = {}
  if GetProfessions and GetProfessionInfo then
    local idx = { GetProfessions() }
    for i = 1, 6 do
      if idx[i] then
        local name, _, rank, max, _, _, line = GetProfessionInfo(idx[i])
        local skill = B.LINES[line or 0] or name
        if skill and rank then out[skill] = { rank = rank, max = max } end
      end
    end
  end
  local skill, info = B.Profession.Open()
  if skill and type(info) == "table" and (info.skillLevel or 0) > 0 then
    out[skill] = { rank = info.skillLevel, max = (info.maxSkillLevel or 0) > 0 and info.maxSkillLevel or (out[skill] and out[skill].max) }
  end
  return out
end

local function KnowsSpell(spell)
  if C_SpellBook and C_SpellBook.IsSpellKnown and C_SpellBook.IsSpellKnown(spell) then return true end
  if IsSpellKnown and IsSpellKnown(spell) then return true end
  local api = rawget(_G, "C_TradeSkillUI")
  local ok, ri = pcall(function() return api and api.GetRecipeInfo and api.GetRecipeInfo(spell) end)
  return ok and type(ri) == "table" and ri.learned == true
end

-- The recipes this character knows of a profession, read again when it may have learned one.
B.known = {}
function B.MyKnown(skill)
  local k = B.known[skill]
  if not k then
    k = {}
    for _, r in ipairs(Known.Recipes(skill)) do if KnowsSpell(r.spell) then k[r.spell] = true end end
    B.known[skill] = k
  end
  return k
end
function B.Forget() B.known = {} end

-- Keep this character's level and skill caps, for when another one is played.
function B.Note()
  local d = DB()
  if not d then return end
  d.charInfo = d.charInfo or {}
  local e = d.charInfo[CW.Char()] or {}
  d.charInfo[CW.Char()] = e
  e.level = UnitLevel and UnitLevel("player") or e.level
  e.max = e.max or {}
  for skill, p in pairs(B.MyProfessions()) do e.max[skill] = p.max end
end

-- Your characters' levels and skill caps: { [name] = { level, max = { [skill] = cap } } } (names without the realm).
function B.Characters()
  B.Note()
  local out = {}
  for key, e in pairs(DB() and DB().charInfo or {}) do
    local name = key:gsub("%-.*$", "")
    out[name] = { level = e.level, max = e.max or {} }
  end
  return out
end

local function Others()
  local mw = rawget(_G, "Marketwright")
  if not (mw and mw.Crafters and mw.Crafters.Mine) then return {} end
  local ok, list = pcall(mw.Crafters.Mine)
  return ok and list or {}
end

-- every profession any of your characters has: { { skill, crafters = { { name, me, rank, max } } } }
function Known.Professions()
  local by, out = {}, {}
  local function add(skill, c)
    if not by[skill] then by[skill] = { skill = skill, crafters = {} } out[#out + 1] = by[skill] end
    table.insert(by[skill].crafters, c)
  end
  local me = CW.Char():gsub("%-.*$", "")
  for skill, p in pairs(B.MyProfessions()) do add(skill, { name = me, me = true, rank = p.rank, max = p.max }) end
  local chars = B.Characters()
  for _, c in ipairs(Others()) do
    if not c.me then
      for skill, rank in pairs(c.profs or {}) do
        add(skill, { name = c.name, rank = rank, max = chars[c.name] and chars[c.name].max[skill] })
      end
    end
  end
  table.sort(out, function(a, b) return a.skill < b.skill end)
  for _, p in ipairs(out) do table.sort(p.crafters, function(a, b) return (a.rank or 0) > (b.rank or 0) end) end
  return out
end

---------------------------------------------------------------------------------------------------------------------
-- The profession window

B.Profession = {}
function B.Profession.Open()
  local api = rawget(_G, "C_TradeSkillUI")
  if not api then return nil end
  for _, f in ipairs({ "IsTradeSkillLinked", "IsTradeSkillGuild", "IsNPCCrafting" }) do
    if api[f] then
      local ok, v = pcall(api[f])
      if ok and v then return nil end
    end
  end
  local info
  for _, f in ipairs({ "GetChildProfessionInfo", "GetBaseProfessionInfo" }) do
    if not info and api[f] then
      local ok, v = pcall(api[f])
      if ok and type(v) == "table" and (v.professionID or v.professionName) then info = v end
    end
  end
  if not info then
    local pf = rawget(_G, "ProfessionsFrame")
    info = pf and pf.IsShown and pf:IsShown() and type(pf.professionInfo) == "table" and pf.professionInfo or nil
  end
  if not info then return nil end
  Parse()
  local skill = B.LINES[info.professionID or 0] or B.LINES[info.parentProfessionID or 0]
  if not skill and info.professionName then
    for _, s in ipairs(skills) do if s == info.professionName then skill = s end end
  end
  if not skill then return nil, info end
  return skill, info
end

---------------------------------------------------------------------------------------------------------------------
-- Prices

B.Plan = {}
local Plan = B.Plan

-- What one sells for on the auction house, as Marketwright has it. Craftwright prices with its own live looks first
-- (its WithPrices): this is what's left when it has none.
function Plan.Value(id)
  return CW.Usual and CW.Usual(id) or nil
end

-- Whether a vendor of your faction's keeps an item in stock without limit (CW.DATA.supply: "A", "H" or "AH", from
-- tools/vendor_supply.csv). Questie lists vendors for far more than that: Darkmoon Faire and Black Market stalls, holiday
-- stock, and herb sellers with one or two at a time (Kingsblood, Strange Dust, Lesser Magic Essence). Counted as a
-- supply, a Darkmoon Faire Dreamfoil at 4s made a 63s herb's crafts look 15 times cheaper.
function Plan.Supply(id)
  local f = (Data().supply or {})[id]
  if not f then return false end
  local fac = UnitFactionGroup and UnitFactionGroup("player")
  if fac == "Alliance" then return f:find("A", 1, true) ~= nil end
  if fac == "Horde" then return f:find("H", 1, true) ~= nil end
  return true
end

-- Marketwright records what merchants charge (Marketwright.Vendor); Craftwright kept them itself until 10 Dec 2026.
local function MerchantPrices()
  local mw = rawget(_G, "Marketwright")
  return mw and mw.Vendor
end

-- What a vendor charges for one, for an item a vendor keeps in stock: what a merchant you visited asked (Marketwright
-- keeps it, account-wide, with your reputation's discount); else, for a supply (Plan.Supply), the game's own price
-- (CW.DATA.buy). The owner, 8 Dec 2026: "why would we pull salt for instance from the AH when the vendor will almost
-- always have the best price". A merchant with only a few (fish, a recipe) isn't a supply to plan on.
function Plan.Vendor(id)
  local mv = MerchantPrices()
  local v = mv and mv.Price(id)
  if v then return v end
  local list = (Data().buy or {})[id]
  if list and list > 0 and Plan.Supply(id) then return list end
  return nil
end

-- What a merchant you visited asked for one it had only a few of, or nil.
function Plan.VendorLimited(id)
  local mv = MerchantPrices()
  return mv and mv.Limited(id) or nil
end

-- This character knows a recipe. Only its own recipes are a way to get a material, since the route has whoever is
-- playing craft it: counting another character's told this one to craft a recipe it doesn't know, and priced the
-- route as if it could.
local function KnownByMe(spell)
  local r = Known.Recipe(spell)
  return r and B.MyKnown(r.skill)[spell] and true or false
end

-- Recipes that make an item, by item
local function Makers(id)
  if not makers then
    Parse()
    makers = {}
    for spell, r in pairs(recipes) do
      if r.item then makers[r.item] = makers[r.item] or {} table.insert(makers[r.item], spell) end
    end
  end
  return makers[id] or {}
end
Known.Makers = Makers   -- the recipes that make an item (the tooltip's craft cost, Profit.lua)

-- Where one is cheapest to get: unit price, "vendor", "auction" or "craft", and the recipe for "craft". Crafting
-- counts when this character knows a recipe for it and its materials (priced the same way, three deep at most)
-- come to less than buying. One only another of your characters knows is bought.
function Plan.Source(id, depth)
  depth = depth or 0
  local buy, how = nil, nil
  local v = Plan.Vendor(id)
  if v then buy, how = v, "vendor"
  else buy, how = Plan.Value(id), "auction" end
  if depth < 3 then
    local best, bestSpell
    for _, spell in ipairs(Makers(id)) do
      if KnownByMe(spell) and not B.OnCooldown(spell) then
        local r = Known.Recipe(spell)
        local cost, priced = 0, true
        for i = 1, #r.reagents, 2 do
          local p = Plan.Source(r.reagents[i], depth + 1)
          if not p then priced = false break end
          cost = cost + p * r.reagents[i + 1]
        end
        local each = priced and cost / math.max(1, r.makes or 1) or nil
        if each and (not best or each < best) then best, bestSpell = each, spell end
      end
    end
    if best and (not buy or best < buy) then return best, "craft", bestSpell end
  end
  return buy, how
end

function B.OnCooldown(spell)
  for _, c in pairs(B.Cooldowns) do if c.spells and c.spells[spell] then return true end end
  return false
end

---------------------------------------------------------------------------------------------------------------------
-- Trainers: what the trainers you've visited listed, at what skill and for what fee (Craftwright's
-- DB.trainerLists, read at each trainer)

-- Put together once and kept (a route asks Trainer.Rank or Get for every recipe, and each ask walked every list):
-- again when a trainer's list is added, replaced or gone, the saved tables are others, or B.Trainer.Changed() says
-- a list was changed in place. CW.RecordTrainer replaces a trainer's list with a new one, which is seen here.
B.Trainer = {}
local merged = {}   -- out: the table; lists, fees: the saved tables it was made from; seen: [a list] = true; n: lists
function B.Trainer.Changed() merged = {} end
local function MergedStill(d)
  if not merged.out or merged.lists ~= (d and d.trainerLists) or merged.fees ~= (d and d.trainerFees) then return false end
  local n = 0
  for _, rec in pairs(merged.lists or {}) do
    for _, e in pairs(rec) do
      if not merged.seen[e] then return false end
      n = n + 1
    end
  end
  return n == merged.n
end
function B.Trainers()
  local d = DB()
  if MergedStill(d) then return merged.out end
  local out, seen, lists = {}, {}, 0
  for _, rec in pairs(d and d.trainerLists or {}) do
    for _, e in pairs(rec) do
      seen[e], lists = true, lists + 1
      for spell, rank in pairs(e.spells or {}) do
        local t = out[spell] or {}
        out[spell] = t
        t.rank = t.rank or rank
        local fee = e.fees and e.fees[spell]
        if fee and (not t.cost or fee < t.cost) then t.cost = fee end
      end
    end
  end
  -- fees Hammerprice had kept, carried over once while it was still installed
  for spell, t in pairs(d and d.trainerFees or {}) do
    local o = out[spell] or {}
    out[spell] = o
    o.rank = o.rank or t.rank
    o.cost = o.cost or t.cost
  end
  merged = { out = out, lists = d and d.trainerLists, fees = d and d.trainerFees, seen = seen, n = lists }
  return out
end
function B.Trainer.Get(spell) return B.Trainers()[spell] end
function B.Trainer.Cost(spell) local t = B.Trainers()[spell] return t and t.cost end
function B.Trainer.Rank(spell) local t = B.Trainers()[spell] return t and t.rank end

---------------------------------------------------------------------------------------------------------------------
-- Leveling

B.Level = {}
local Level = B.Level

-- Your characters with a profession, highest skill first: { name, me, rank, max, known = { [spell] = true } }.
function Level.Learners(skill)
  local out = {}
  local mine = B.MyProfessions()[skill]
  if mine then
    out[1] = { name = CW.Char():gsub("%-.*$", ""), me = true, rank = mine.rank, max = mine.max, known = B.MyKnown(skill) }
  end
  local chars = B.Characters()
  for _, c in ipairs(Others()) do
    if not c.me and c.profs and c.profs[skill] then
      out[#out + 1] = { name = c.name, rank = c.profs[skill], max = chars[c.name] and chars[c.name].max[skill],
                        known = c.known or {} }
    end
  end
  table.sort(out, function(a, b)
    if (a.me and 1 or 0) ~= (b.me and 1 or 0) then return a.me end
    return (a.rank or 0) > (b.rank or 0)
  end)
  return out
end

-- The chance one craft gives a point: certain below yellow, none from grey, and falling evenly between.
function Level.Chance(spell, rank)
  local r = Known.Recipe(spell)
  if not (r and r.yellow and r.grey and rank) then return 0 end
  if rank < r.yellow then return 1 end
  if rank >= r.grey then return 0 end
  return (r.grey - rank) / (r.grey - r.yellow)
end

-- The skill a recipe can be learned at.
function Level.LearnAt(spell)
  local r = Known.Recipe(spell)
  if not r then return nil end
  return r.rank or B.Trainer.Rank(spell) or (B.Auto[spell] and 1) or r.yellow
end

-- Where a recipe is learned: { kind = "item", items, item, price, from }, { kind = "auto" }, or
-- { kind = "trainer", price }.
function Level.Source(spell)
  local items = {}
  for id in ((Data().teach or {})[spell] or ""):gmatch("%d+") do items[#items + 1] = tonumber(id) end
  if items[1] then
    local best, price, from
    for _, id in ipairs(items) do
      local v, a = Plan.Vendor(id) or Plan.VendorLimited(id), Plan.Value(id)
      if v and (not price or v < price) then best, price, from = id, v, "vendor" end
      if a and (not price or a < price) then best, price, from = id, a, "auction" end
    end
    return { kind = "item", items = items, item = best or items[1], price = price, from = from }
  end
  if B.Auto[spell] then return { kind = "auto" } end
  return { kind = "trainer", price = B.Trainer.Cost(spell) }
end

---------------------------------------------------------------------------------------------------------------------

-- What Hammerprice had kept that Craftwright can't read from the game, carried over once while it's still installed:
-- the trainers' fees, and your other characters' levels and skill caps. Nothing of Hammerprice's own data is used.
function B.CarryOver()
  local d, hp = DB(), rawget(_G, "Hammerprice")
  if not (d and type(hp) == "table" and type(hp.db) == "table") or d.hpCarried then return false end
  local n = 0
  d.trainerFees = d.trainerFees or {}
  for spell, t in pairs(type(hp.db.trainers) == "table" and hp.db.trainers or {}) do
    if type(t) == "table" and tonumber(spell) and not d.trainerFees[tonumber(spell)] then
      d.trainerFees[tonumber(spell)] = { rank = tonumber(t.rank), cost = tonumber(t.cost) }
      n = n + 1
    end
  end
  d.charInfo = d.charInfo or {}
  local realm = CW.Char():match("%-(.*)$") or ""
  for _, c in pairs(type(hp.db.characters) == "table" and hp.db.characters or {}) do
    local name = type(c) == "table" and c.name
    if name and (c.surname or "") ~= "" then name = name .. " " .. c.surname end
    if name and not d.charInfo[name .. "-" .. realm] then
      local e = { level = tonumber(c.level), max = {} }
      local pr = c.crafting and c.crafting.professions
      for skill, p in pairs(type(pr) == "table" and pr or {}) do if type(p) == "table" then e.max[skill] = tonumber(p.max) end end
      d.charInfo[name .. "-" .. realm] = e
    end
  end
  d.hpCarried = true
  B.Trainer.Changed()
  if CW.Log then CW.Log("carried over from Hammerprice: %d trainer fees", n) end
  return true
end

---------------------------------------------------------------------------------------------------------------------
-- The book checked against the game. When a profession window of yours opens, each recipe the game lists is looked
-- up in the book: is it there, does it make the same thing and as many, from the same materials, and does the book
-- have you knowing it as the game does. One the game gives no count or materials for isn't confirmed ("the game
-- gave no details for"). Then what the book has for that profession that the game doesn't list. A
-- little a frame (B.CHECK_STEP), once a window open, and not again for the same profession within B.CHECK_AGAIN.
-- Kept in CraftwrightDB.bookCheck[skill], logged in one line, and sent with the errors the add-ons catch to whoever
-- makes them (Marketwright's Errors.lua, Errors.Report). Nothing in chat: /craft check says it.

B.CHECK_STEP = 40      -- recipes a frame
B.CHECK_KEEP = 25      -- findings kept a profession
B.CHECK_AGAIN = 300    -- seconds before the same profession is checked again this session
B.CHECK_WAIT = 2       -- seconds after the window opens: its list is in by then

-- at: [skill] = GetTime() checked; run: the check under way; want: when a window opened that's waiting for one
local Check = { at = {} }
B.CheckState = Check

-- What the game says of one recipe: { name, learned, item, min, max, mats = { [id] = n } }, or nil. min, max and mats
-- only when the game gave them: without both there's nothing to compare (CheckOne).
local function GameSide(api, id)
  local okI, ri = pcall(api.GetRecipeInfo, id)
  ri = okI and type(ri) == "table" and ri or nil
  local s
  if api.GetRecipeSchematic then
    local okS, v = pcall(api.GetRecipeSchematic, id, false)
    s = okS and type(v) == "table" and v or nil
  end
  if not (ri or s) then return nil end
  local g = { name = ri and ri.name or (s and s.name), learned = ri and ri.learned }
  if s then
    g.item = tonumber(s.outputItemID)
    if g.item == 0 then g.item = nil end
    g.min, g.max = tonumber(s.quantityMin), tonumber(s.quantityMax)
    if not (g.min and g.min > 0 and g.max and g.max >= g.min) then g.min, g.max = nil, nil end
    -- the materials every craft takes, as CW.AskGameRecipe reads them: not the optional slots
    local basic = Enum and Enum.CraftingReagentType and Enum.CraftingReagentType.Basic or 1
    for _, slot in ipairs(s.reagentSlotSchematics or {}) do
      local rg = slot.reagents and slot.reagents[1]
      if (slot.reagentType == nil or slot.reagentType == basic) and slot.required ~= false and rg and rg.itemID
         and (slot.quantityRequired or 0) > 0 then
        g.mats = g.mats or {}
        g.mats[rg.itemID] = (g.mats[rg.itemID] or 0) + slot.quantityRequired
      end
    end
  end
  return g
end

-- An item's name for a finding, which is kept and sent as written: the game's, else one Craftwright keeps
-- (CW.KnownName), and the game is asked for it so the next check has it. A number only when nothing names it.
local function ItemName(id)
  local GI = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  local name = GI and GI(id)
  if name then return name end
  if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
  local ok, kept = pcall(function() return CW.KnownName and CW.KnownName(id) end)
  return ok and type(kept) == "string" and kept or ("item " .. id)
end
local function Makes(min, max)
  if not min then return "?" end
  return (min == max or not max) and tostring(min) or (min .. "-" .. max)
end
local function MatsText(m)
  local ids = {}
  for id in pairs(m) do ids[#ids + 1] = id end
  table.sort(ids)
  local out = {}
  for _, id in ipairs(ids) do out[#out + 1] = m[id] .. " " .. ItemName(id) end
  return #out > 0 and table.concat(out, ", ") or "nothing"
end
local function SameMats(a, b)
  for id, n in pairs(a) do if b[id] ~= n then return false end end
  for id in pairs(b) do if not a[id] then return false end end
  return true
end

local function Found(c, text)
  c.differ = c.differ + 1
  if #c.found < B.CHECK_KEEP then c.found[#c.found + 1] = text end
end

-- One recipe the game lists.
local function CheckOne(c, api, id)
  c.seen[id] = true
  local g = GameSide(api, id)
  if not g then c.unanswered = c.unanswered + 1 return end
  c.checked = c.checked + 1
  local r = Known.Recipe(id)
  local name = (g.name or ("recipe " .. id)) .. " (" .. id .. ")"
  if not r then Found(c, name .. ": not in the book") c.bad[#c.bad + 1] = id return end
  local wrong = {}
  if r.skill ~= c.skill then wrong[#wrong + 1] = "the book has it under " .. tostring(r.skill) end
  if g.item and g.item ~= r.item then
    wrong[#wrong + 1] = "makes " .. ItemName(g.item) .. ", the book says " .. (r.item and ItemName(r.item) or "nothing")
  end
  local bmin, bmax = r.makesMin or r.makes, r.makesMax or r.makes
  if g.min and (g.min ~= bmin or g.max ~= bmax) then
    wrong[#wrong + 1] = "makes " .. Makes(g.min, g.max) .. ", the book says " .. Makes(bmin, bmax)
  end
  if g.mats then
    local bm = {}
    for i = 1, #(r.reagents or {}), 2 do bm[r.reagents[i]] = (bm[r.reagents[i]] or 0) + (r.reagents[i + 1] or 0) end
    if not SameMats(g.mats, bm) then wrong[#wrong + 1] = "takes " .. MatsText(g.mats) .. "; the book says " .. MatsText(bm) end
  end
  if g.learned ~= nil then
    local mine = B.MyKnown(r.skill)[id] and true or false
    if g.learned and not mine then wrong[#wrong + 1] = "you know it, the book says you don't"
    elseif mine and not g.learned then wrong[#wrong + 1] = "the book says you know it, the game doesn't" end
  end
  if wrong[1] then
    Found(c, name .. ": " .. table.concat(wrong, "; "))
    c.bad[#c.bad + 1] = id
  elseif g.min and g.mats then
    c.ok[#c.ok + 1] = id
  else
    -- the game didn't give how many it makes or its materials (no schematic, or one without them): nothing was
    -- compared, so it isn't confirmed, and what an earlier check confirmed is left as it was
    c.unread = c.unread + 1
  end
end

-- The summary line: what's logged, sent, and said by /craft check.
function B.CheckSummary(e)
  local unread = e.unread or 0   -- none in a check kept by an older copy
  local parts = { e.checked .. " checked" }
  if e.differ > 0 then parts[#parts + 1] = e.differ .. " differ"
  elseif unread == 0 then parts[#parts + 1] = "all match the book" end
  if unread > 0 then parts[#parts + 1] = unread .. " the game gave no details for" end
  if (e.notListed or 0) > 0 then parts[#parts + 1] = e.notListed .. " more in the book the game doesn't list" end
  if (e.unanswered or 0) > 0 then parts[#parts + 1] = e.unanswered .. " the game didn't answer" end
  return e.skill .. ": " .. table.concat(parts, ", ")
end

local function Finish(c)
  Check.run = nil
  -- what the book has for this profession that the game didn't list
  local known = B.MyKnown(c.skill)
  for _, r in ipairs(Known.Recipes(c.skill)) do
    if not c.seen[r.spell] then
      if known[r.spell] then
        Found(c, (Known.Display(r) or ("recipe " .. r.spell)) .. " (" .. r.spell .. "): the book says you know it, the game doesn't list it")
      else
        c.notListed = c.notListed + 1
      end
    end
  end
  local e = { at = CW.Now(), char = CW.Char(), skill = c.skill, listed = #c.ids, checked = c.checked, differ = c.differ,
              notListed = c.notListed, unanswered = c.unanswered, unread = c.unread, found = c.found, frames = c.frames }
  local d = DB()
  local ok = {}
  if d then
    d.bookCheck = type(d.bookCheck) == "table" and d.bookCheck or {}
    d.bookCheck[c.skill] = e
    -- each recipe confirmed, kept account-wide until a later check finds it differs: /craft check's total
    d.bookSeen = type(d.bookSeen) == "table" and d.bookSeen or {}
    for _, id in ipairs(c.ok) do d.bookSeen[id] = e.at end
    for _, id in ipairs(c.bad) do d.bookSeen[id] = nil end
    for _, r in ipairs(Known.Recipes(c.skill)) do if d.bookSeen[r.spell] then ok[#ok + 1] = r.spell end end
  end
  local line = B.CheckSummary(e)
  if CW.Log then CW.Log("book check: %s (%d frames)", line, c.frames) end
  -- to whoever makes Craftwright, with the errors the add-ons catch (one per profession, sent again when it changes),
  -- and the profession's recipes this account has confirmed, for their total
  local mw = rawget(_G, "Marketwright")
  if mw and mw.Errors and mw.Errors.Report then
    pcall(mw.Errors.Report, "book:" .. c.skill, "Craftwright " .. line, c.found, ok[1] and table.concat(ok, ",") or nil)
  end
  return e
end

local function Step()
  local c = Check.run
  if not c then return end
  local ok, err = pcall(function()
    local api = rawget(_G, "C_TradeSkillUI")
    c.frames = c.frames + 1
    local stop = math.min(#c.ids, c.i + B.CHECK_STEP)
    for i = c.i + 1, stop do CheckOne(c, api, c.ids[i]) end
    c.i = stop
    if c.i < #c.ids then C_Timer.After(0, Step) else Finish(c) end
  end)
  if not ok then
    Check.run = nil
    if CW.Log then CW.Log("book check error: %s", tostring(err)) end
    if CW.Caught then CW.Caught(err, "the book check") end
  end
end

-- Check the open profession window of yours against the book. force: even if checked lately. false and why when not.
function B.Check(force)
  if Check.run then return false, "busy" end
  if CW.On and not CW.On() then return false, "off" end
  local api = rawget(_G, "C_TradeSkillUI")
  if not (api and api.GetAllRecipeIDs and api.GetRecipeInfo) then return false, "no list" end
  local skill, info = B.Profession.Open()
  skill = skill or (type(info) == "table" and info.professionName) or nil   -- one the book hasn't got at all
  if not skill then return false, "no window" end
  if not force and Check.at[skill] and GetTime() - Check.at[skill] < B.CHECK_AGAIN then return false, "recent" end
  local ok, ids = pcall(api.GetAllRecipeIDs)
  if not (ok and type(ids) == "table" and ids[1]) then return false, "empty" end
  Check.at[skill], Check.want = GetTime(), nil
  Check.run = { skill = skill, ids = ids, i = 0, seen = {}, found = {}, checked = 0, differ = 0, notListed = 0,
                unanswered = 0, unread = 0, frames = 0, ok = {}, bad = {} }
  C_Timer.After(0, Step)
  return true
end

-- How much of the book has been confirmed against the game: by this account's checks, and on the collector by
-- guildmates' too (Marketwright's Errors.Confirmed). Each recipe counted once, whoever confirmed it.
-- { total, done, mine, theirs, skills = { { skill, total, done } } }
function B.Coverage()
  local d = DB()
  local mine = d and type(d.bookSeen) == "table" and d.bookSeen or {}
  local theirs = {}
  local mw = rawget(_G, "Marketwright")
  if mw and mw.Errors and mw.Errors.Confirmed then
    local ok, t = pcall(mw.Errors.Confirmed)
    if ok and type(t) == "table" then theirs = t end
  end
  local out = { total = 0, done = 0, mine = 0, theirs = 0, skills = {} }
  for _, skill in ipairs(Known.Skills()) do
    local s = { skill = skill, total = 0, done = 0 }
    for _, r in ipairs(Known.Recipes(skill)) do
      s.total = s.total + 1
      if mine[r.spell] then s.done, out.mine = s.done + 1, out.mine + 1
      elseif theirs[r.spell] then s.done, out.theirs = s.done + 1, out.theirs + 1 end
    end
    out.total, out.done = out.total + s.total, out.done + s.done
    out.skills[#out.skills + 1] = s
  end
  return out
end

local function Thousands(n)
  local s = tostring(n)
  while true do
    local t, k = s:gsub("^(%d+)(%d%d%d)", "%1,%2")
    s = t
    if k == 0 then return s end
  end
end

function B.CoverageLines()
  local c = B.Coverage()
  if c.total == 0 then return {} end
  local who = c.theirs > 0 and (" (%s by you, %s more by guildmates)"):format(Thousands(c.mine), Thousands(c.theirs)) or ""
  local out = { ("Checked against the game: %s of %s recipes%s."):format(Thousands(c.done), Thousands(c.total), who) }
  local started, none = {}, {}
  for _, s in ipairs(c.skills) do
    if s.done > 0 then started[#started + 1] = ("%s %d of %d"):format(s.skill, s.done, s.total)
    else none[#none + 1] = s.skill end
  end
  if started[1] then out[#out + 1] = "   So far: " .. table.concat(started, ", ") .. "." end
  if none[1] then out[#out + 1] = "   Nobody has opened: " .. table.concat(none, ", ") .. "." end
  return out
end

-- /craft check [profession]: the latest of each, or every finding kept for one.
function CW.BookCheckLines(which)
  local d = DB()
  local all = d and type(d.bookCheck) == "table" and d.bookCheck or {}
  local skills = {}
  for s in pairs(all) do skills[#skills + 1] = s end
  table.sort(skills)
  which = strtrim((which or ""):lower())
  if not skills[1] then
    local out = which == "" and B.CoverageLines() or {}
    out[#out + 1] = "no check of your own yet. Open a profession window and the recipe book checks itself against the game."
    return out
  end
  local one
  if which ~= "" then
    for _, s in ipairs(skills) do if s:lower():find(which, 1, true) == 1 then one = s end end
    if not one then return { "no check of " .. which .. " yet. Checked: " .. table.concat(skills, ", ") .. "." } end
  end
  local mw = rawget(_G, "Marketwright")
  local out = one and {} or B.CoverageLines()
  for _, s in ipairs(one and { one } or skills) do
    local e = all[s]
    local ago = mw and mw.Ago and mw.Ago(e.at or 0) or ""
    out[#out + 1] = (B.CheckSummary(e):gsub("^([^:]*):", "%1, " .. ago .. ":"):gsub("|", "||"))
    local show = one and #(e.found or {}) or math.min(5, #(e.found or {}))
    for i = 1, show do out[#out + 1] = "   " .. tostring(e.found[i]):gsub("|", "||") end
    local more = (e.differ or 0) - show
    if more > 0 then out[#out + 1] = ("   and %d more%s"):format(more, one and "" or (": /craft check " .. s:lower())) end
  end
  return out
end

local cev = CreateFrame("Frame")
for _, e in ipairs({ "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_CLOSE" }) do pcall(cev.RegisterEvent, cev, e) end
cev:SetScript("OnEvent", function(_, e)
  if e == "TRADE_SKILL_CLOSE" then
    -- closed part way: nothing kept, and checked again next time
    if Check.run then Check.at[Check.run.skill] = nil end
    Check.run, Check.want = nil, nil
  elseif e == "TRADE_SKILL_SHOW" then
    Check.want = GetTime()
    C_Timer.After(B.CHECK_WAIT, function() if Check.want then B.Check() end end)
  elseif Check.want and GetTime() - Check.want >= B.CHECK_WAIT then
    B.Check()   -- the list came in late
  end
end)

function B.OnReady(fn) fn() end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "SKILL_LINES_CHANGED", "LEARNED_SPELL_IN_SKILL_LINE", "NEW_RECIPE_LEARNED",
                     "TRADE_SKILL_LIST_UPDATE", "PLAYER_LEVEL_UP" }) do
  pcall(ev.RegisterEvent, ev, e)
end
ev:SetScript("OnEvent", function(_, e)
  if e ~= "PLAYER_LEVEL_UP" then B.Forget() end
  pcall(B.Note)
end)
