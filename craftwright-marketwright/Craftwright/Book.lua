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

-- Until Data.lua is built from the game's tables, the recipes Hammerprice Crafting has loaded stand in, read as the
-- game runs (nothing of it is copied into Craftwright). Goes with Data.lua's first build.
local function Interim()
  local hp = rawget(_G, "Hammerprice")
  local K = type(hp) == "table" and hp.Craft
  if not (K and K.Known and K.Known.Skills and K.Known.Recipes) then return {} end
  local d = { recipes = {}, teach = {}, lines = {}, icons = {}, cooldowns = {}, auto = "" }
  for _, skill in ipairs(K.Known.Skills() or {}) do
    local list = {}
    for _, r in ipairs(K.Known.Recipes(skill) or {}) do
      local mats = {}
      for i = 1, #(r.reagents or {}), 2 do mats[#mats + 1] = r.reagents[i] .. ":" .. r.reagents[i + 1] end
      local n = math.floor(r.makes or 1)
      list[#list + 1] = table.concat({ r.spell, r.item or 0, n, n, r.rank or 0, r.yellow or 0, r.grey or 0,
                                       table.concat(mats, ";") }, ",")
    end
    d.recipes[skill] = list
  end
  for spell, items in pairs(type(hp.RecipeItems) == "table" and hp.RecipeItems or {}) do
    d.teach[spell] = type(items) == "table" and table.concat(items, ",") or tostring(items)
  end
  local who = hp.Who or {}
  for line, name in pairs(type(who.SKILL_LINES) == "table" and who.SKILL_LINES or {}) do d.lines[line] = name end
  for name, icon in pairs(type(who.PROFESSION_ICONS) == "table" and who.PROFESSION_ICONS or {}) do d.icons[name] = icon end
  local auto = {}
  for sp in pairs(type(hp.RecipeAuto) == "table" and hp.RecipeAuto or {}) do auto[#auto + 1] = sp end
  d.auto = table.concat(auto, ",")
  d.cooldowns = type(hp.Cooldowns) == "table" and hp.Cooldowns or {}
  return d
end

local interim
local function Data()
  if CW.DATA then return CW.DATA end
  if not interim or not next(interim.recipes or {}) then interim = Interim() end
  return interim
end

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
function B.Reset() recipes, bySkill, skills, makers, interim = nil, nil, nil, nil, nil B.known = {} B.Load() end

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

-- What a vendor charges for one: what the merchants you've visited asked (DB.vendor, account-wide).
function Plan.Vendor(id)
  local d = DB()
  local v = d and d.vendor and d.vendor[id]
  return v and v > 0 and v or nil
end

-- Keep what the open merchant charges for each item it sells for money.
function B.RecordMerchant()
  local d = DB()
  if not (d and GetMerchantNumItems and GetMerchantItemInfo and GetMerchantItemID) then return 0 end
  d.vendor = d.vendor or {}
  local n = 0
  for i = 1, GetMerchantNumItems() or 0 do
    local id = GetMerchantItemID(i)
    local _, _, price, stack, _, _, _, extended = GetMerchantItemInfo(i)
    if id and price and price > 0 and not extended then
      d.vendor[id] = math.floor(price / math.max(1, stack or 1) + 0.5)
      n = n + 1
    end
  end
  return n
end

-- Who of yours knows a recipe
local function KnownByAnyone(spell)
  local r = Known.Recipe(spell)
  if r and B.MyKnown(r.skill)[spell] then return true end
  for _, c in ipairs(Others()) do if c.known and c.known[spell] then return true end end
  return false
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

-- Where one is cheapest to get: unit price, "vendor", "auction" or "craft", and the recipe for "craft". Crafting
-- counts when one of your characters knows a recipe for it and its materials (priced the same way, three deep at most)
-- come to less than buying.
function Plan.Source(id, depth)
  depth = depth or 0
  local buy, how = nil, nil
  local v = Plan.Vendor(id)
  if v then buy, how = v, "vendor"
  else buy, how = Plan.Value(id), "auction" end
  if depth < 3 then
    local best, bestSpell
    for _, spell in ipairs(Makers(id)) do
      if KnownByAnyone(spell) and not B.OnCooldown(spell) then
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

B.Trainer = {}
function B.Trainers()
  local out = {}
  local d = DB()
  for _, rec in pairs(d and d.trainerLists or {}) do
    for _, e in pairs(rec) do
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
      local v, a = Plan.Vendor(id), Plan.Value(id)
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
  if CW.Log then CW.Log("carried over from Hammerprice: %d trainer fees", n) end
  return true
end

function B.OnReady(fn) fn() end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "SKILL_LINES_CHANGED", "LEARNED_SPELL_IN_SKILL_LINE", "NEW_RECIPE_LEARNED",
                     "TRADE_SKILL_LIST_UPDATE", "MERCHANT_SHOW", "MERCHANT_UPDATE", "PLAYER_LEVEL_UP" }) do
  pcall(ev.RegisterEvent, ev, e)
end
ev:SetScript("OnEvent", function(_, e)
  if e == "MERCHANT_SHOW" or e == "MERCHANT_UPDATE" then
    pcall(B.RecordMerchant)
    return
  end
  -- every add-on is loaded by now: the interim recipes can be read (see Interim)
  if e == "PLAYER_LOGIN" and not CW.DATA then B.Reset() end
  if e ~= "PLAYER_LEVEL_UP" then B.Forget() end
  pcall(B.Note)
end)
