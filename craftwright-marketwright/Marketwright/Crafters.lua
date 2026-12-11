-- Who can make what, for the guild: each of your characters' professions and the recipes they know that make an
-- item, read quietly (no window opens) and shared over the guild channel with guildmates who have Marketwright.
--
-- A character's recipes are read from its spellbook at login and whenever it learns one (Recipes.lua lists the
-- spells to look for), and from its profession window's list when that opens. Hammerprice's record of your other
-- characters counts too, for ones not played since Marketwright came along.
--
--   Marketwright.Crafters.Mine()    your characters here: { { name, me, mine, profs = { [skill] = rank }, known = { [spell] = true } } }
--   Marketwright.Crafters.Guild()   guildmates' characters, as they last sent them: { { name, by, at, profs, known } }
--   Marketwright.Crafters.Scan()    read this character again now

local MW = Marketwright
local I = MW.I
local C = {}
MW.Crafters = C

local KIND, VERSION = "C", "1"
local SEND_EVERY = 60

-- The game's skill line ids, and WoW Forever's own for the same professions.
local SKILL_LINES = {
  [40] = "Poisons", [2988] = "Poisons", [129] = "First Aid", [2942] = "First Aid",
  [164] = "Blacksmithing", [2938] = "Blacksmithing", [165] = "Leatherworking", [2945] = "Leatherworking",
  [171] = "Alchemy", [2937] = "Alchemy", [182] = "Herbalism", [2944] = "Herbalism", [185] = "Cooking", [2939] = "Cooking",
  [186] = "Mining", [2946] = "Mining", [197] = "Tailoring", [2948] = "Tailoring", [202] = "Engineering",
  [2941] = "Engineering", [333] = "Enchanting", [2940] = "Enchanting", [356] = "Fishing", [2943] = "Fishing",
  [393] = "Skinning", [2947] = "Skinning",
}

local function Short(name) return (name or ""):gsub("%-.*$", "") end

local spells = {}
local function Spells(skill)
  if not spells[skill] then
    local list = {}
    for id in ((MW.RecipeSpells or {})[skill] or ""):gmatch("%d+") do list[#list + 1] = tonumber(id) end
    spells[skill] = list
  end
  return spells[skill]
end

-- This character's professions: { [skill] = rank }.
local function Professions()
  local out = {}
  if GetProfessions and GetProfessionInfo then
    local idx = { GetProfessions() }
    for i = 1, 6 do
      if idx[i] then
        local name, _, rank, _, _, _, line = GetProfessionInfo(idx[i])
        local skill = SKILL_LINES[line or 0] or name
        if skill and rank then out[skill] = rank end
      end
    end
  elseif GetNumSkillLines and GetSkillLineInfo then
    for i = 1, GetNumSkillLines() do
      local name, header, _, rank = GetSkillLineInfo(i)
      if not header and name and MW.RecipeSpells and MW.RecipeSpells[name] then out[name] = rank end
    end
  end
  return out
end

local function Knows(spell)
  if C_SpellBook and C_SpellBook.IsSpellKnown and C_SpellBook.IsSpellKnown(spell) then return true end
  if IsSpellKnown and IsSpellKnown(spell) then return true end
  local ri = C_TradeSkillUI and C_TradeSkillUI.GetRecipeInfo and C_TradeSkillUI.GetRecipeInfo(spell)
  return type(ri) == "table" and ri.learned == true
end

local function Record()
  local d = I.DB()
  d.chars = d.chars or {}
  local me = MW.Me()
  d.chars[me] = d.chars[me] or {}
  local r = d.chars[me]
  r.crafting = r.crafting or { known = {}, profs = {} }
  return r.crafting
end

local Send
-- Read this character: its professions, and every recipe of them its spellbook knows. Only adds to what it knows
-- of a profession it still has (a read that comes back empty mustn't wipe one), and drops professions it's left.
function C.Scan(extra)
  local profs = Professions()
  local c = Record()
  local changed = false
  local known, held = {}, {}
  for skill in pairs(profs) do for _, sp in ipairs(Spells(skill)) do held[sp] = true end end
  -- what it knew stays while its profession does; a recipe of one it dropped goes
  for spell in pairs(c.known or {}) do if held[spell] then known[spell] = true end end
  for skill in pairs(profs) do
    for _, sp in ipairs(Spells(skill)) do
      if not known[sp] and Knows(sp) then known[sp] = true end
    end
  end
  for _, sp in ipairs(extra or {}) do if held[sp] then known[sp] = true end end
  for sp in pairs(known) do if not (c.known or {})[sp] then changed = true end end
  for sp in pairs(c.known or {}) do if not known[sp] then changed = true end end
  for skill, rank in pairs(profs) do if (c.profs or {})[skill] ~= rank then changed = true end end
  for skill in pairs(c.profs or {}) do if not profs[skill] then changed = true end end
  c.profs, c.known, c.market, c.at = profs, known, MW.HomeKey(), I.Now()
  if changed then
    local n = 0
    for _ in pairs(known) do n = n + 1 end
    I.Log("crafters: this character knows %d recipes that make something", n)
    if Send then Send(false) end
  end
  return changed
end

-- The open profession window's list: what it says is learned (no more than every few seconds: it updates a lot).
local windowAt
local function ReadWindow()
  if windowAt and GetTime() - windowAt < 10 then return end
  windowAt = GetTime()
  local TS = C_TradeSkillUI
  if not (TS and TS.GetAllRecipeIDs and TS.GetRecipeInfo) then return end
  local ids = TS.GetAllRecipeIDs() or {}
  local learned = {}
  for _, id in ipairs(ids) do
    local ri = TS.GetRecipeInfo(id)
    if type(ri) == "table" and ri.learned then learned[#learned + 1] = id end
  end
  if #learned > 0 then C.Scan(learned) end
end

---------------------------------------------------------------------------------------------------------------------
-- Yours, and guildmates'

-- Hammerprice's record of your characters, for ones not played since Marketwright was installed.
local function FromHammerprice(out, seen)
  local hp = rawget(_G, "Hammerprice")
  local ok, list = pcall(function() return hp.Inventory.Characters(true) end)
  local myGUID = UnitGUID and UnitGUID("player")
  local mine
  for _, c in ipairs(out) do if c.me then mine = c end end
  for _, ch in ipairs(ok and list or {}) do
    local cr = ch.rec and ch.rec.crafting
    local name = Short(ch.name)
    if cr and mine and myGUID and ch.guid == myGUID then
      -- this character, under another name in Hammerprice's record: one of you, with what either knows
      for sp in pairs(cr.known or {}) do mine.known[sp] = true end
    elseif cr and seen[name] then
      -- both read this character: what either knows
      for _, c in ipairs(out) do
        if c.name == name then for sp in pairs(cr.known or {}) do c.known[sp] = true end end
      end
    elseif cr and cr.professions then
      local profs, any = {}, false
      for skill, p in pairs(cr.professions) do if p.rank then profs[skill], any = p.rank, true end end
      if any then
        seen[name] = true
        local known = {}
        for sp in pairs(cr.known or {}) do known[sp] = true end
        out[#out + 1] = { name = name, me = ch.guid == myGUID, mine = true, profs = profs, known = known }
      end
    end
  end
end

function C.Mine()
  local out, seen = {}, {}
  local market, me = MW.HomeKey(), MW.Me()
  for key, r in pairs(I.DB().chars or {}) do
    local c = r.crafting
    if c and c.market == market and next(c.profs or {}) then
      local name = Short(key)
      local known = {}
      for sp in pairs(c.known or {}) do known[sp] = true end
      seen[name] = true
      out[#out + 1] = { name = name, me = key == me, mine = true, profs = c.profs, known = known }
    end
  end
  FromHammerprice(out, seen)
  table.sort(out, function(a, b)
    if (a.me and 1 or 0) ~= (b.me and 1 or 0) then return a.me end
    return a.name < b.name
  end)
  return out
end

local function GuildStore()
  local d = I.DB()
  d.guildCrafters = d.guildCrafters or {}
  local key = MW.HomeKey()
  d.guildCrafters[key] = d.guildCrafters[key] or {}
  return d.guildCrafters[key]
end

-- A guildmate's own line kept under their first name ("Based", sent by "Based Gaymer"): an older copy's, from before
-- full names (6 Dec 2026). Their line comes in full now, so this one is a second, stale copy of the same character.
-- The owner, 8 Dec 2026: "full names have to be used. that's how wow forever works. based is on here twice".
local function OwnFirstName(name, by)
  local full = Short(by)
  return full:sub(1, #name + 1) == name .. " "
end
C.OwnFirstName = OwnFirstName

function C.Guild()
  local mine = {}
  for _, c in ipairs(C.Mine()) do mine[c.name] = true end
  local out, store = {}, GuildStore()
  for name, c in pairs(store) do
    if OwnFirstName(name, c.by) then store[name] = nil
    elseif not mine[name] then out[#out + 1] = { name = name, by = c.by, at = c.at, profs = c.profs or {}, known = c.known or {} } end
  end
  table.sort(out, function(a, b) return a.name < b.name end)
  return out
end

---------------------------------------------------------------------------------------------------------------------
-- Over the guild channel. A line a character: name, professions (skill=rank;...), recipe spells.

function C.Text()
  local lines = { MW.HomeKey() .. "\t" .. VERSION }
  for _, c in ipairs(C.Mine()) do
    local profs, list = {}, {}
    for skill, rank in pairs(c.profs) do profs[#profs + 1] = skill .. "=" .. rank end
    table.sort(profs)
    for sp in pairs(c.known) do list[#list + 1] = sp end
    table.sort(list)
    lines[#lines + 1] = c.name .. "\t" .. table.concat(profs, ";") .. "\t" .. table.concat(list, ",")
  end
  return table.concat(lines, "\n")
end

local lastSent
Send = function(force)
  if not (MW.Sync and MW.Sync.On()) then return false end
  local text = C.Text()
  if #C.Mine() == 0 or (not force and text == lastSent) then return false end
  lastSent = text
  MW.Sync.Send(KIND, "me", C.Text)
  I.Log("crafters: sent who can make what (%d bytes)", #text)
  return true
end
C.Send = Send

local function Got(sender, text)
  local head, rest = text:match("^([^\n]*)\n?(.*)$")
  local market, version = (head or ""):match("^([^\t]*)\t?(.*)$")
  if market ~= MW.HomeKey() or version ~= VERSION then return end
  local mine = {}
  for _, c in ipairs(C.Mine()) do mine[c.name] = true end
  local store, n, sent = GuildStore(), 0, {}
  for line in (rest or ""):gmatch("[^\n]+") do
    local name, profText, spellText = line:match("^([^\t]+)\t([^\t]*)\t?(.*)$")
    -- the sender's own line, in first name (a copy from before 6 Dec 2026): named in full, as the channel names them
    if name and OwnFirstName(name, sender) then name = Short(sender) end
    if name then sent[name] = true end
    if name and not mine[name] then
      local profs, known = {}, {}
      for skill, rank in profText:gmatch("([^;=]+)=(%d+)") do profs[skill] = tonumber(rank) end
      for sp in spellText:gmatch("%d+") do known[tonumber(sp)] = true end
      store[name] = { by = sender, at = I.Now(), profs = profs, known = known }
      n = n + 1
    end
  end
  -- their whole list comes each time: a character of theirs kept from before and not in it now is gone, or was a
  -- name since given in full (one of their other characters, sent under its first name)
  for name, c in pairs(store) do
    if not sent[name] and Short(c.by) == Short(sender) then store[name] = nil end
  end
  I.Log("crafters: %s sent %d character(s)", sender, n)
  MW.Changed()
end

---------------------------------------------------------------------------------------------------------------------

local ev = CreateFrame("Frame")
-- One of each kind waiting at a time ("window": the profession window's list; "scan": the spellbook). Until 11 Dec
-- 2026 they shared one mark, so a recipe learned while the window's read waited was not read until the next login.
local pending = {}
local function Soon(what, fn, delay)
  if pending[what] then return end
  pending[what] = true
  C_Timer.After(delay or 1, function()
    pending[what] = nil
    local ok, err = pcall(fn)
    if not ok then I.Log("crafters error: %s", tostring(err)) end
  end)
end
ev:RegisterEvent("PLAYER_LOGIN")
for _, e in ipairs({ "SKILL_LINES_CHANGED", "NEW_RECIPE_LEARNED", "LEARNED_SPELL_IN_SKILL_LINE", "TRADE_SKILL_SHOW",
                     "TRADE_SKILL_LIST_UPDATE" }) do
  ev:RegisterEvent(e)
end
ev:SetScript("OnEvent", function(_, e)
  if e == "PLAYER_LOGIN" then
    if MW.Sync and MW.Sync.Register then
      MW.Sync.Register(KIND, Got)
      -- a guildmate just logged in: they may not have ours
      MW.Sync.OnHello(function() C_Timer.After(1 + math.random() * 4, function() Send(true) end) end)
    end
    C_Timer.After(5, function() pcall(C.Scan) end)
    C_Timer.After(15, function() Send(true) end)
    C_Timer.NewTicker(SEND_EVERY, function() Send(false) end)
    return
  end
  if not I.DB() then return end
  if e == "TRADE_SKILL_SHOW" or e == "TRADE_SKILL_LIST_UPDATE" then Soon("window", ReadWindow, 1)
  else Soon("scan", C.Scan, 2) end
end)
