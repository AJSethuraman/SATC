-- Minimal WoW + Hammerprice stubs for Craftwright tests (Lua 5.x).
unpack = unpack or table.unpack
local G = _G
ADDON_ROOT = ADDON_ROOT or "."

-- time
NOW, SERVER = 1000, 1700000000
function GetTime() return NOW end
function GetServerTime() return SERVER end
function date(f, t) return os.date(f, t) end
local timers, tickers = {}, {}
C_Timer = {
  After = function(d, fn) timers[#timers + 1] = { at = NOW + d, fn = fn } end,
  NewTicker = function(d, fn) tickers[#tickers + 1] = { d = d, fn = fn, next = NOW + d } return {} end,
}
function Advance(sec)
  local stop = NOW + sec
  while true do
    local best, bi
    for i, t in ipairs(timers) do if t.at <= stop and (not best or t.at < best.at) then best, bi = t, i end end
    local bt
    for _, t in ipairs(tickers) do if t.next <= stop and (not bt or t.next < bt.next) then bt = t end end
    if best and (not bt or best.at <= bt.next) then
      table.remove(timers, bi); NOW = math.max(NOW, best.at); best.fn()
    elseif bt then
      NOW = math.max(NOW, bt.next); bt.next = bt.next + bt.d; bt.fn()
    else break end
  end
  NOW = stop
end

-- fonts: width ~ size * 0.56 per char
local function FontObj(name, size) local o = { name = name, size = size } G[name] = o return o end
FontObj("GameFontNormal", 12) FontObj("GameFontNormalSmall", 10) FontObj("GameFontHighlight", 12)
FontObj("GameFontHighlightSmall", 10) FontObj("GameFontNormalLarge", 16) FontObj("GameFontHighlightLarge", 16)
FontObj("GameFontHighlightMedium", 14)
local function TextWidth(text, size)
  local plain = tostring(text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  local w = 0
  for ch in plain:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
    if ch:match("[A-Z]") then w = w + 0.68 elseif ch:match("[mwMW]") then w = w + 0.8
    elseif ch:match("[il%.%s']") then w = w + 0.3 else w = w + 0.55 end
  end
  return w * size
end
FONTSTRINGS = {}

-- widgets
local Widget = {}
local function noop() end
local wmeta = { __index = function(t, k) local v = Widget[k] if v then return v end if type(k) == "string" and k:match("^%u") then return noop end return nil end }
ALLFRAMES = {}
local function new(kind, parent, name)
  local o = setmetatable({ kind = kind, parent = parent, shown = true, scripts = {}, points = {}, w = 0, h = 0, level = 1, alpha = 1 }, wmeta)
  if name then G[name] = o end
  if kind == "Frame" or kind == "Button" then ALLFRAMES[#ALLFRAMES + 1] = o end
  return o
end
function EnumerateFrames(f)
  if not f then return ALLFRAMES[1] end
  for i, x in ipairs(ALLFRAMES) do if x == f then return ALLFRAMES[i + 1] end end
end
function Widget.CreateTexture(self) return new("Texture", self) end
function Widget.CreateFontString(self, name, layer, font)
  local o = new("FontString", self)
  o.font = font and G[font] or G.GameFontHighlightSmall
  FONTSTRINGS[#FONTSTRINGS + 1] = o
  return o
end
function Widget.SetText(self, t) self.text = t end
function Widget.GetText(self) return self.text end
function Widget.SetFontObject(self, f) self.font = type(f) == "string" and G[f] or f end
function Widget.GetFontObject(self) return self.font end
function Widget.GetFont(self) return "Fonts\\FRIZQT__.TTF", self.font and self.font.size or 10, "" end
function Widget.SetFont(self, path, size) self.font = { size = size } end
function Widget.GetUnboundedStringWidth(self) return TextWidth(self.text, self.font and self.font.size or 10) end
function Widget.GetStringWidth(self) local w = self:GetUnboundedStringWidth() return (self.w > 0) and math.min(w, self.w) or w end
function Widget.SetWidth(self, w) self.w = w end
function Widget.SetHeight(self, h) self.h = h end
function Widget.SetSize(self, w, h) self.w, self.h = w, h end
function Widget.GetWidth(self) return self.w end
function Widget.GetHeight(self) return self.h end
function Widget.Show(self) self.shown = true if self.scripts.OnShow then self.scripts.OnShow(self) end end
function Widget.Hide(self) local was = self.shown self.shown = false if was and self.scripts.OnHide then self.scripts.OnHide(self) end end
function Widget.SetShown(self, s) if s then self:Show() else self:Hide() end end
function Widget.IsShown(self) return self.shown end
-- Visible: shown, and so is every frame it's in, and each of those frames has a place on screen. The game draws no
-- frame without one (a SetPoint or SetAllPoints), nor anything in it: the Market window was shown with none and
-- nothing appeared (6 Dec 2026), while this said it was visible.
function Widget.IsVisible(self)
  local o = self
  while o do
    if not rawget(o, "shown") then return false end
    if o ~= UIParent and o.kind ~= "Texture" and o.kind ~= "FontString" and #o.points == 0 then return false end
    o = rawget(o, "parent")
  end
  return true
end
function Widget.SetAllPoints(self, to) self.points[#self.points + 1] = { "ALL", to } end
function Widget.SetScript(self, k, fn) self.scripts[k] = fn end
function Widget.GetScript(self, k) return self.scripts[k] end
function Widget.HookScript(self, k, fn) local old = self.scripts[k] self.scripts[k] = function(...) if old then old(...) end fn(...) end end
function Widget.Click(self, button) if self.scripts.OnClick then self.scripts.OnClick(self, button or "LeftButton") end end
function Widget.GetFrameLevel(self) return self.level end
function Widget.SetFrameLevel(self, l) self.level = l end
function Widget.SetPoint(self, ...) self.points[#self.points + 1] = { ... } end
function Widget.SetColorTexture(self, r, g, b, a) self.rgba = { r, g, b, a } end
function Widget.SetTextColor(self, r, g, b, a) self.tc = { r, g, b, a } end
function Widget.ClearAllPoints(self) self.points = {} end
function Widget.GetPoint(self) local p = self.points[1] or { "CENTER", nil, "CENTER", 0, 0 } return p[1], p[2], p[3], p[4], p[5] end
function Widget.HasFocus(self) return false end
function Widget.SetAlpha(self, a) self.alpha = a end
function Widget.GetAlpha(self) return self.alpha end
function Widget.SetScale(self, s) self.scale = s end
function Widget.GetName(self) return self.name end
function Widget.GetParent(self) return rawget(self, "parent") end
function Widget.SetAttribute(self, k, v) self.attrs = self.attrs or {} self.attrs[k] = v end
function Widget.GetAttribute(self, k) return self.attrs and self.attrs[k] end
function CreateFrame(kind, name, parent, template)
  local o = new(kind, parent, name)
  o.name = name
  if kind == "Frame" or kind == "Button" or kind == "EditBox" or kind == "ScrollFrame" then o.shown = true end
  return o
end
UIParent = new("Frame")
GameTooltip = new("GameTooltip")
TIP = {}
function GameTooltip:SetOwner() TIP = {} end
function GameTooltip:SetText(t) TIP[#TIP + 1] = tostring(t) end
function GameTooltip:AddLine(t) TIP[#TIP + 1] = tostring(t) end
function GameTooltip:AddDoubleLine(l, r) TIP[#TIP + 1] = tostring(l) .. "  |  " .. tostring(r) end
function GameTooltip:SetItemByID(id) TIP[#TIP + 1] = "[item " .. id .. "]" end
-- what the tooltip shows when the mouse goes down: TIPITEM (an id), over TIPOWNER
function GameTooltip:GetItem() if TIPITEM then return ITEMS[TIPITEM] and ITEMS[TIPITEM].name or "x", "|Hitem:" .. TIPITEM .. "::::|h[x]|h" end end
function GameTooltip:GetOwner() return TIPOWNER end
CTRL, ALT = false, false
function IsControlKeyDown() return CTRL end
function IsAltKeyDown() return ALT end
UIErrorsFrame = new("Frame")
UISpecialFrames = {}
SlashCmdList = {}
NUM_BAG_SLOTS = 4
function BreakUpLargeNumbers(n) return tostring(n) end
-- as the game's: the second argument is the characters to trim (whitespace when it's missing). So strtrim(s:gsub(...))
-- trims gsub's count, "1", and leaves the spaces: /mw flips on read as " on" until 6 Dec 2026
function strtrim(s, chars)
  local set = "[" .. (chars ~= nil and tostring(chars) or " \t\r\n"):gsub("[%]%^%-%%]", "%%%0") .. "]"
  return (s:gsub("^" .. set .. "+", ""):gsub(set .. "+$", ""))
end
function GetBuildInfo() return "1.0", "1", "x", 16001 end
function UnitName() return "Jesus Macy" end
function GetRealmName() return "Forever" end
MONEY = 500000
function GetMoney() return MONEY end
PRINTS = {}
function print(...) local t = {} for i = 1, select("#", ...) do t[#t + 1] = tostring(select(i, ...)) end PRINTS[#PRINTS + 1] = table.concat(t, " ") io.write(table.concat(t, " "), "\n") end

-- items and bags
ITEMS = {}  -- id -> { name, icon, stack, sell }
BAGS = {}   -- [bag][slot] = { itemID, stackCount }
BANK = {}   -- id -> count
for b = 0, 4 do BAGS[b] = {} end
BAGS[-1] = {}
BANKSIZE = 28
MAIL = {}
function CountBank(id) local n = 0 for s = 1, BANKSIZE do local e = BAGS[-1][s] if e and e.itemID == id then n = n + e.stackCount end end return n end
PLATES = {}   -- unit -> npc id
function UnitGUID(unit) if PLATES[unit] then return "Creature-0-1-2-3-" .. PLATES[unit] .. "-0000" end return "Player-1" end
BAGSIZE = 16
function CountBags(id) local n = 0 for b = 0, 4 do for s = 1, BAGSIZE do local e = BAGS[b][s] if e and e.itemID == id then n = n + e.stackCount end end end return n end
function AddItem(id, n)
  local stack = ITEMS[id].stack
  for b = 0, 4 do for s = 1, BAGSIZE do local e = BAGS[b][s]
    if n > 0 and e and e.itemID == id and e.stackCount < stack then local t = math.min(n, stack - e.stackCount) e.stackCount = e.stackCount + t n = n - t end end end
  for b = 0, 4 do for s = 1, BAGSIZE do
    if n > 0 and not BAGS[b][s] then local t = math.min(n, stack) BAGS[b][s] = { itemID = id, stackCount = t } n = n - t end end end
  return n
end
function RemoveItem(id, n)
  for b = 0, 4 do for s = 1, BAGSIZE do local e = BAGS[b][s]
    if n > 0 and e and e.itemID == id then local t = math.min(n, e.stackCount) e.stackCount = e.stackCount - t n = n - t if e.stackCount == 0 then BAGS[b][s] = nil end end end end
end
function FillBags(id) for b = 0, 4 do for s = 1, BAGSIZE do if not BAGS[b][s] then BAGS[b][s] = { itemID = id, stackCount = 1 } end end end end
C_Item = {
  GetItemCount = function(id, bank) return CountBags(id) + (bank and CountBank(id) or 0) end,
  GetItemNameByID = function(id) return ITEMS[id] and ITEMS[id].name end,
  GetItemIconByID = function(id) return ITEMS[id] and ITEMS[id].icon or 134400 end,
  GetItemMaxStackSizeByID = function(id) return ITEMS[id] and ITEMS[id].stack end,
  GetItemInfo = function(id) local i = ITEMS[id] if not i then return nil end return i.name, "link", 1, 1, 1, "", "", i.stack, "", i.icon, i.sell end,
  RequestLoadItemDataByID = noop,
}
C_Container = {
  GetContainerNumSlots = function(b) return b == -1 and BANKSIZE or BAGSIZE end,
  GetContainerNumFreeSlots = function(b) local n = 0 for s = 1, BAGSIZE do if not BAGS[b][s] then n = n + 1 end end return n, 0 end,
  GetContainerItemInfo = function(b, s) local e = BAGS[b][s] if not e then return nil end return { itemID = e.itemID, stackCount = e.stackCount, quality = 1, isLocked = false } end,
  UseContainerItem = function(b, s)
    if b == -1 then local e = BAGS[-1][s] BAGS[-1][s] = nil AddItem(e.itemID, e.stackCount) return end
    SOLD = (SOLD or 0) + 1 BAGS[b][s] = nil
  end,
}
C_Spell = { GetSpellName = function(id) return RECIPES[id] and RECIPES[id].name end }

-- profession state
PROF = { name = "Blacksmithing", rank = 55, max = 75, open = false }
function GetProfessions() return 1, nil, nil, nil, nil end
function GetProfessionInfo(i) return PROF.name, 136241, PROF.rank, PROF.max, 0, 0, 164 end
CRAFTED = {}
C_TradeSkillUI = {
  OpenTradeSkill = function(line) PROF.open = true FireEvent("TRADE_SKILL_SHOW") return true end,
  CloseTradeSkill = function() PROF.open = false BLIZZ_SHOWN = false FireEvent("TRADE_SKILL_CLOSE") end,
  CraftRecipe = function(spell, n) CRAFTED[#CRAFTED + 1] = { spell, n } end,
}

-- merchant / trainer
MERCHANT = {}  -- list of { id, price, stack }
function GetMerchantNumItems() return #MERCHANT end
function GetMerchantItemID(i) return MERCHANT[i] and MERCHANT[i].id end
function GetMerchantItemMaxStack(i) return 20 end
BOUGHT = {}
function GetMerchantItemInfo(i) local m = MERCHANT[i] if not m then return nil end return "item", 1, m.price, m.stack or 1, -1, true, true, false end
function BuyMerchantItem(i, n) BOUGHT[#BOUGHT + 1] = { MERCHANT[i].id, n } AddItem(MERCHANT[i].id, n) end
TRAINER = {}
function GetNumTrainerServices() return #TRAINER end
function GetTrainerServiceInfo(i) return TRAINER[i].name, TRAINER[i].kind end
function GetTrainerServiceCost(i) return TRAINER[i].cost end
function BuyTrainerService(i) TRAINER[i].kind = "used" LEARNED_CALL = i end

-- events
EVENTFRAMES = {}
local regs = {}
function Widget.RegisterEvent(self, e)
  regs[e] = regs[e] or {}
  for _, f in ipairs(regs[e]) do if f == self then return end end
  table.insert(regs[e], self)
end
function Widget.UnregisterEvent(self, e)
  for i, f in ipairs(regs[e] or {}) do if f == self then table.remove(regs[e], i) return end end
end
function Widget.IsEventRegistered(self, e)
  for _, f in ipairs(regs[e] or {}) do if f == self then return true end end
  return false
end
function FireEvent(e, ...)
  local list = {}
  for i, fr in ipairs(regs[e] or {}) do list[i] = fr end
  for _, fr in ipairs(list) do if fr.scripts.OnEvent then fr.scripts.OnEvent(fr, e, ...) end end
end

-- Craftwright's book of recipes (Book.lua) stood in for: RECIPES are the recipes, MARKET and VENDOR the prices,
-- KNOWN what this character knows, LEARN_SRC where a recipe is learned. unit_book.lua tests the real one.
-- No Hammerprice: Craftwright doesn't use it (the owner, 6 Dec 2026: "it's time to completely break from hammerprice").
RECIPES = {}   -- spell -> { spell, name, item, makes, reagents, yellow, grey, rank }
MARKET = {}    -- id -> value
VENDOR = {}    -- id -> price
PRICEDB = {}   -- id -> rec
LEDGER = {}
Hammerprice = nil
AHCALLS = {}
-- auction house answers, as the game gives them to Marketwright
-- what Marketwright's latest look at an item saw: { b = lowest, q = how many, v = value, t = when } (nil: none)
function Seen(id, rec)
  local m = Marketwright.I.Market()
  m.searched = m.searched or {}
  m.searched[id] = rec and { b = rec.b, q = rec.q or 0, v = rec.v, t = rec.t } or nil
end
function AHFire(e, a, b)
  if e == "HP_COMMODITY_RESULTS" then return Marketwright.AH.Deliver("commodity", a, b or {}, true) end
  if e == "HP_ITEM_RESULTS" then return Marketwright.AH.Deliver("item", a.itemID, b or {}, true) end
  if e == "HP_AH_BOUGHT" then return FireEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", a) end
end

local K = {}
BOOK = K
K.LINES = { [164] = "Blacksmithing", [197] = "Tailoring" }
K.ICONS = { Blacksmithing = 136241, Tailoring = 136249 }
K.SkillLine = function(s) return s == "Blacksmithing" and 164 or 197 end
K.Auto = {}
K.Cooldowns = {}
TRAINERS = {}   -- spell -> { rank, cost }: what trainers you've visited listed
K.Trainers = function() return TRAINERS end
K.Trainer = {
  Get = function(sp) return TRAINERS[sp] end,
  Cost = function(sp) local t = TRAINERS[sp] return t and t.cost end,
  Rank = function(sp) local t = TRAINERS[sp] return t and t.rank end,
}
CHARINFO = {}   -- name -> { level, max = { [skill] = cap } }
K.Characters = function() return CHARINFO end
K.CarryOver = function() end
K.OnReady = function(fn) fn() end
KNOWN = {}
LEARN_SRC = {}  -- spell -> source
K.Known = {
  Recipe = function(spell) return RECIPES[spell] end,
  Recipes = function(skill) local out = {} for _, r in pairs(RECIPES) do if r.skill == skill then out[#out + 1] = r end end table.sort(out, function(a, b) return a.spell < b.spell end) return out end,
  Skills = function() return { "Blacksmithing", "Tailoring" } end,
  Professions = function() return { { skill = "Blacksmithing", crafters = { { me = true, rank = PROF.rank, max = PROF.max } } } } end,
  Display = function(r) return r.name, nil, 1, 134400 end,
  DifficultyAt = function(spell, rank)
    local r = RECIPES[spell] if not r then return nil end
    if rank < r.yellow then return "optimal" end
    if rank < math.floor((r.yellow + r.grey) / 2) then return "medium" end
    if rank < r.grey then return "easy" end
    return "trivial"
  end,
}
K.Profession = { Open = function()
  if PROF.open and (BLIZZ_SHOWN or not EMPTY_INFO_WHEN_HIDDEN) then return PROF.name, { skillLevel = PROF.rank, maxSkillLevel = PROF.max } end
  return nil
end }
K.Plan = {
  Value = function(id) return MARKET[id] end,
  Vendor = function(id) return VENDOR[id] end,
}
PLAN_VALUES_SEEN = {}
K.Plan.Source = function(id)
  local v = K.Plan.Vendor(id)
  if v then PLAN_VALUES_SEEN[id] = v return v, "vendor" end
  local a = K.Plan.Value(id)
  PLAN_VALUES_SEEN[id] = a
  return a, "auction"
end
K.Level = {
  LearnAt = function(spell) return RECIPES[spell] and RECIPES[spell].rank end,
  Source = function(spell)
    local src = LEARN_SRC[spell]
    if src and src.kind == "item" and src.dynamic then
      -- as Hammerprice does: the vendor's price, or the auction value when lower
      local id = src.item
      local pr, at = K.Plan.Vendor(id), "vendor"
      local v = K.Plan.Value(id)
      if v and (not pr or v < pr) then pr, at = v, "auction" end
      return { kind = "item", items = { id }, item = id, price = pr, from = pr and at or nil }
    end
    return src or { kind = "trainer" }
  end,
  Learners = function(skill) if skill ~= "Blacksmithing" or NO_LEARNER then return {} end return { { me = true, rank = PROF.rank, max = PROF.max, known = KNOWN } } end,
  Chance = function(spell, rank) local r = RECIPES[spell] if rank < r.yellow then return 1 end if rank >= r.grey then return 0 end return (r.grey - rank) / (r.grey - r.yellow) end,
}
-- a tiny planner: at each point the cheapest recipe per point among the (possibly patched) list
K.Level.Build = function(skill, from, to, opts)
  PLAN_VALUES_SEEN = {}
  local list = K.Known.Recipes(skill)
  local out = { steps = {}, cost = 0, crafts = 0 }
  local step
  for s = from, to - 1 do
    local best, bs, bp
    for _, r in ipairs(list) do
      local has = opts.known[r.spell]
      local p = K.Level.Chance(r.spell, s)
      if (has or (opts.learn and s >= (r.rank or 1))) and p > 0 then
        local cost = 0
        for i = 1, #r.reagents, 2 do local v = K.Plan.Source(r.reagents[i]) PLAN_VALUES_SEEN[r.reagents[i]] = v cost = cost + (v or 0) * r.reagents[i + 1] end
        if opts.sell and r.item then
          local v = K.Plan.Value(r.item)
          local value = v and math.floor(v * (r.makes or 1) * 0.95 + 0.5) or (ITEMS[r.item].sell * (r.makes or 1))
          PLAN_OUTPUT_VALUE = PLAN_OUTPUT_VALUE or {}
          PLAN_OUTPUT_VALUE[r.item] = value
          cost = cost - value
        end
        local score = cost / p
        if not best or score < bs then best, bs, bp = r, score, p end
      end
    end
    if not best then out.stuck = true break end
    if not step or step.spell ~= best.spell then
      step = { spell = best.spell, from = s, to = s, crafts = 0, cost = 0, learnCost = 0 }
      if not opts.known[best.spell] then step.learn = LEARN_SRC[best.spell] or { kind = "trainer" } end
      out.steps[#out.steps + 1] = step
    end
    step.to = s + 1
    step.crafts = step.crafts + 1 / bp
    step.cost = step.cost + bs
  end
  for _, st in ipairs(out.steps) do out.cost = out.cost + st.cost out.crafts = out.crafts + math.ceil(st.crafts - 1e-9) end
  out.reached = to
  return out
end

MW_ROOT = MW_ROOT or "/mnt/user-data/outputs/Marketwright"
function LoadAddon()
  -- Marketwright first (Craftwright depends on it), with its auction house and mailbox stood in for
  if not rawget(_G, "Marketwright") then
    C_ChatInfo = C_ChatInfo or {}
    C_ChatInfo.RegisterAddonMessagePrefix = C_ChatInfo.RegisterAddonMessagePrefix or function() return true end
    C_ChatInfo.SendAddonMessage = C_ChatInfo.SendAddonMessage or function() return 0 end
    IsInGuild = IsInGuild or function() return false end
    for _, f in ipairs({ "Marketwright.lua", "Errors.lua", "Kit.lua", "AH.lua", "Inventory.lua", "Sync.lua", "Record.lua", "Recipes.lua", "Crafters.lua", "History.lua", "Repair.lua", "Charts.lua", "Flips.lua", "Resell.lua", "FlipsPanel.lua", "Settings.lua" }) do
      local chunk = loadfile(MW_ROOT .. "/" .. f)
      if chunk or f ~= "Charts.lua" then assert(chunk, f)("Marketwright", {}) end
    end
    FireEvent("ADDON_LOADED", "Marketwright")
    MarketwrightDB.autoScan = false
    local AH = Marketwright.AH
    AH.Ready = function() return true end
    AH.Search = function(id) AHCALLS[#AHCALLS + 1] = { "search", id } return true end
    AH.StartCommodityPurchase = function(id, n) AHCALLS[#AHCALLS + 1] = { "start", id, n } end
    AH.ConfirmCommodityPurchase = function(id, n) AHCALLS[#AHCALLS + 1] = { "confirm", id, n } end
    AH.CancelCommodityPurchase = function() AHCALLS[#AHCALLS + 1] = { "cancel" } end
    AH.BuyAuction = function(aid, c) AHCALLS[#AHCALLS + 1] = { "bid", aid, c } end
    -- bags and bank as the game counts them; the mailbox as last read: MAIL[id]
    Marketwright.Inventory.Has = function(id) return CountBags(id), CountBank(id), MAIL[id] or 0 end
    Marketwright.Inventory.MailAt = function() return MAIL_AT end
  end
  local ns = {}
  if REAL_BOOK then assert(loadfile(TEST_ROOT .. "/book_data.lua"))("Craftwright", ns) end
  for _, f in ipairs({ "Book.lua", "Core.lua", "Time.lua", "Movement.lua", "Profit.lua", "UI.lua", "GearSets.lua" }) do
    local chunk = loadfile(ADDON_ROOT .. "/" .. f)
    if chunk or f ~= "GearSets.lua" then assert(chunk, f)("Craftwright", ns) end
  end
  if not REAL_BOOK then ns.Book = BOOK end
  return ns
end

-- Blizzard's window: shows itself when it hears TRADE_SKILL_SHOW
BLIZZ = CreateFrame("Frame", "UIParentStub")
BLIZZ:RegisterEvent("TRADE_SKILL_SHOW")
BLIZZ:RegisterEvent("TRADE_SKILL_CLOSE")
BLIZZ:SetScript("OnEvent", function(_, e) BLIZZ_SHOWN = (e == "TRADE_SKILL_SHOW") end)
EMPTY_INFO_WHEN_HIDDEN = true

-- Questie, HereBeDragons, the game's map waypoint
QVENDORS = {}   -- item -> { npc }
QNPCS = {}      -- npc -> { name, subName, spawns, friendlyToFaction }
SHOWN_NPC, WAYPOINT = {}, nil
local qmods = {
  QuestieDB = {
    QueryItemSingle = function(id, field) if field == "vendors" then return QVENDORS[id] end end,
    QueryNPCSingle = function(npc, field) local n = QNPCS[npc] return n and n[field] end,
    IsFriendlyToPlayer = function(f) return f == nil or f == "AH" or f == "H" end,
  },
  ZoneDB = { GetUiMapIdByAreaId = function(self, area) return area == 1638 and 88 or nil end },
  QuestieMap = {
    ShowNPC = function(self, npc) SHOWN_NPC[npc] = true end,
    UnloadManualFrames = function(self, npc) SHOWN_NPC[npc] = nil end,
  },
}
QMODS = qmods
QOBJS = {}
qmods.QuestieDB.QueryObjectSingle = function(id, field) local o = QOBJS[id] return o and o[field] end
qmods.QuestieMap.ShowObject = function(self, id) SHOWN_NPC[id] = true end
qmods.QuestieMap.UnloadManualFrames = function(self, id) SHOWN_NPC[id] = nil end
QuestieLoader = { ImportModule = function(self, name) qmods[name] = qmods[name] or {} return qmods[name] end }
function UnitFactionGroup() return "Horde" end
PLAYER_X, PLAYER_Y, FACING = 500, 500, 0
local hbd = {
  GetPlayerWorldPosition = function() return PLAYER_X, PLAYER_Y, 1 end,
  GetWorldCoordinatesFromZone = function(self, x, y, map) return x * 1000, y * 1000, 1 end,
  GetWorldDistance = function(self, inst, ox, oy, dx, dy) local a, b = dx - ox, dy - oy return math.sqrt(a * a + b * b), a, b end,
  GetWorldVector = function(self, inst, ox, oy, dx, dy)
    local d = math.sqrt((dx - ox) ^ 2 + (dy - oy) ^ 2)
    local ang = (math.atan2 or math.atan)(-(dx - ox), dy - oy)
    if ang > 0 then ang = 2 * math.pi - ang else ang = -ang end
    return ang, d
  end,
}
LibStub = function(name, silent) if name == "HereBeDragons-2.0" then return hbd end end
function GetPlayerFacing() return FACING end
C_Map = {
  CanSetUserWaypointOnMap = function(map) return true end,
  SetUserWaypoint = function(p) WAYPOINT = p end,
  ClearUserWaypoint = function() WAYPOINT = nil end,
  GetMapInfo = function(map) return { name = map == 88 and "Thunder Bluff" or "Somewhere" } end,
}
UiMapPoint = { CreateFromCoordinates = function(map, x, y) return { map = map, x = x, y = y } end }
C_SuperTrack = { SetSuperTrackedUserWaypoint = function() SUPERTRACK = true end }

function strsplit(sep, str)
  local out = {}
  for piece in (str .. sep):gmatch("(.-)" .. sep:gsub("%p", "%%%0")) do out[#out + 1] = piece end
  return unpack(out)
end
CVARS = { nameplateShowFriends = "0", nameplateShowFriendlyNPCs = "0" }
function GetCVar(n) return CVARS[n] end
function SetCVar(n, v) CVARS[n] = tostring(v) end
RAIDMARK = {}
function SetRaidTarget(unit, i) RAIDMARK[unit] = i end
function GetRaidTargetIndex(unit) return RAIDMARK[unit] end
PLATEFRAMES = {}
C_NamePlate = {
  GetNamePlateForUnit = function(unit) PLATEFRAMES[unit] = PLATEFRAMES[unit] or CreateFrame("Frame") return PLATEFRAMES[unit] end,
  GetNamePlates = function() return {} end,
}
function GetUnitSpeed() return 0 end

ERR_INV_FULL = "Inventory is full."
function UnitCastingInfo() return CASTING end
SOUNDS = 0
function PlaySound() SOUNDS = SOUNDS + 1 end
function UIErrorsFrame:AddMessage(t) ERRMSG = t end

-- gossip (an NPC's chat window)
GOSSIP_OPTS, GOSSIP_PICKED, GOSSIP_QUESTS, SHIFT = {}, nil, 0, false
C_GossipInfo = {
  GetOptions = function() return GOSSIP_OPTS end,
  GetNumAvailableQuests = function() return GOSSIP_QUESTS end,
  SelectOption = function(id) GOSSIP_PICKED = id end,
}
function IsShiftKeyDown() return SHIFT end

-- the mailbox's inbox: { { sender, cod, gm, items = { { id, count } } } }
INBOX = {}
function GetInboxNumItems() return #INBOX, #INBOX end
function GetInboxHeaderInfo(i)
  local m = INBOX[i] if not m then return nil end
  return nil, nil, m.sender or "x", m.subject or "", 0, m.cod or 0, 30, #m.items, false, false, false, false, m.gm or false
end
function GetInboxItem(i, a)
  local m = INBOX[i] local it = m and m.items[a]
  if not it then return nil end
  return ITEMS[it[1]] and ITEMS[it[1]].name or "?", it[1], 1, it[2]
end
MAILTAKES = 0
function TakeInboxItem(i, a)
  local m = INBOX[i] local it = m and m.items[a]
  if not it then return end
  MAILTAKES = MAILTAKES + 1
  AddItem(it[1], it[2])
  if MAIL[it[1]] then MAIL[it[1]] = math.max(0, MAIL[it[1]] - it[2]) end
  table.remove(m.items, a)
  if #m.items == 0 then table.remove(INBOX, i) end
  FireEvent("MAIL_INBOX_UPDATE")
end
C_Mail = { IsCommandPending = function() return false end }
ATTACHMENTS_MAX_RECEIVE = 12
