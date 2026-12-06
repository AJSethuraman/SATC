-- Craftwright core: the leveling plan, live prices, what the next step needs, and the one action that gets you
-- there (learn, buy, craft or sell). The window (UI.lua) shows it; the big button and the keybind run it.
-- Recipes, the plan math and the auction house calls come from Hammerprice and Hammerprice Crafting.
local _, CW = ...
_G.Craftwright = CW

local HP, K
local S = { books = {}, ctx = {} }
CW.S = S

local DEFAULTS = {
  target = {}, skip = {}, base = {}, learned = {}, made = {}, skillBy = {},
  learn = true, resale = "vendor", minListed = 20, makeOwn = true, buyAhead = true, ahTrust = 0.75, autoTravel = true, autoLearn = true, autoMail = true, sellCrafts = true, autoRefresh = true, autoOpen = false, flipMin = 100, flipMinGear = 1000,
  compact = false, shown = false, scale = 1, debug = false,
}
local DB

local COIN, BAG, BOOK = 133784, 133633, 133741   -- INV_Misc_Coin_01, INV_Misc_Bag_08, INV_Misc_Book_09
CW.ICON = { coin = COIN, bag = BAG, book = BOOK, unknown = 134400 }

local BOOK_FRESH = 30 * 60    -- our own search of an item counts as live this long
local RECENT = 3 * 3600       -- Hammerprice's lowest buyout counts as recent this long
local GONE = 12 * 3600        -- a look that found none listed (a search, or a full scan) counts this long

---------------------------------------------------------------------------------------------------------------------
-- Helpers

local LOG = {}
-- The log: this session's last 400 lines for /cw log, and the last CW.LOG_KEEP kept across reloads and logins in
-- CraftwrightDB.log (about 300 KB at most), each with its date, a line marking where each session starts.
CW.LOG_KEEP = 3000
function CW.LogTrim(t, keep)
  if #t <= keep then return t end
  local out = {}
  for i = #t - keep + 1, #t do out[#out + 1] = t[i] end
  return out
end
function CW.Log(fmt, ...)
  local ok, line = pcall(string.format, fmt, ...)
  line = date("%m-%d %H:%M:%S ") .. (ok and line or tostring(fmt))
  LOG[#LOG + 1] = line
  if #LOG > 450 then LOG = CW.LogTrim(LOG, 400) end
  if DB then
    DB.log = DB.log or {}
    DB.log[#DB.log + 1] = line
    -- trimmed a few hundred at a time, not a line at a time
    if #DB.log > CW.LOG_KEEP + 300 then DB.log = CW.LogTrim(DB.log, CW.LOG_KEEP) end
  end
  if DB and DB.debug and CW.Out then CW.Out("|cff888888CW|r " .. line) end
end
function CW.LogLines() return LOG end
function CW.LogStart()
  DB.log = CW.LogTrim(DB.log or {}, CW.LOG_KEEP)
  local get = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
  local okV, v = pcall(get or function() end, "Craftwright", "Version")
  CW.Log("=== session: %s, Craftwright %s ===", CW.Char(), okV and tostring(v) or "?")
end
-- Chat lines go to the chat tab named in DB.chatTab ("SI" unless set: /cw chat <tab>), else the main one.
local function Out(line)
  local mw = rawget(_G, "Marketwright")
  local f = mw and mw.ChatFrame and mw.ChatFrame(DB and DB.chatTab)
  if f then f:AddMessage(line) else print(line) end
end
CW.Out = Out
function CW.Say(msg) Out("|cffff8c26Craftwright:|r " .. msg) end
function CW.DB() return DB end

function CW.Now() return GetServerTime and GetServerTime() or time() end
function CW.Char() return (UnitName("player") or "?") .. "-" .. (GetRealmName and GetRealmName() or "") end

function CW.Money(c)
  if not c then return "?" end
  c = c < 0 and -math.floor(-c + 0.5) or math.floor(c + 0.5)   -- whole coppers first: -0.4 is 0c, not "-0c"
  local neg = c < 0
  c = math.abs(c)
  local g, s, k = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
  local out
  if g >= 100 then out = (BreakUpLargeNumbers and BreakUpLargeNumbers(g) or tostring(g)) .. "g"
  elseif g > 0 then out = s > 0 and (g .. "g " .. s .. "s") or (g .. "g")
  elseif s > 0 then out = k > 0 and (s .. "s " .. k .. "c") or (s .. "s")
  else out = k .. "c" end
  return neg and ("-" .. out) or out
end

function CW.Ago(t)
  if not t then return "never" end
  local d = math.max(0, CW.Now() - t)
  if d < 60 then return "just now" end
  if d < 3600 then return math.floor(d / 60) .. "m ago" end
  if d < 86400 then return math.floor(d / 3600) .. "h ago" end
  return math.floor(d / 86400) .. "d ago"
end

CW.pending = {}
function CW.ItemName(id)
  if not id then return "?" end
  local name = C_Item.GetItemNameByID and C_Item.GetItemNameByID(id)
  if not name and C_Item.GetItemInfo then name = C_Item.GetItemInfo(id) end
  if not name then
    CW.pending[id] = true
    if C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(id) end
    return "Item " .. id
  end
  return name
end

function CW.ItemIcon(id)
  if not id then return CW.ICON.unknown end
  return (C_Item.GetItemIconByID and C_Item.GetItemIconByID(id)) or (GetItemIcon and GetItemIcon(id)) or CW.ICON.unknown
end

-- How many to a bag slot, or nil when the game hasn't loaded the item yet. Kept once seen (DB.stackSizes), like
-- vendor prices: a recipe at 3c under a vendor's price is a click each, whether or not it's loaded this session.
function CW.StackSize(id)
  local n = C_Item.GetItemMaxStackSizeByID and C_Item.GetItemMaxStackSizeByID(id)
  if not n and C_Item.GetItemInfo then n = select(8, C_Item.GetItemInfo(id)) end
  if n and DB and id then
    DB.stackSizes = DB.stackSizes or {}
    if DB.stackSizes[id] ~= n then DB.stackSizes[id] = n end
  elseif not n and DB and DB.stackSizes and id then
    n = DB.stackSizes[id]
  end
  -- not loaded yet (most gear, until you've seen it): anything worn is one to a bag slot, which the game always knows
  if not n then
    local instant = C_Item.GetItemInfoInstant or rawget(_G, "GetItemInfoInstant")
    local ok, _, _, _, slot = pcall(instant or error, id)
    if ok and type(slot) == "string" and slot ~= "" and slot ~= "INVTYPE_AMMO" and slot ~= "INVTYPE_THROWN"
       and slot ~= "INVTYPE_NON_EQUIP_IGNORE" then n = 1 end
  end
  return n
end

-- Items whose game data gives a vendor price that vendors won't pay: "The merchant doesn't want that item". The
-- game's figure can't be trusted for these, so they count as selling to a vendor for nothing.
--   5530 Blinding Powder: the data says 1s 25c (Wowhead's Classic and Forever pages say the same), and a Forever
--        player's comment there, bought off the auction house to vendor: "The vendor does not want that item".
--        The owner, 5 Dec 2026: "it cannot be sold to vendors".
-- More are learned as you play: a vendor refusing one adds it to DB.noVendor (CW.NoVendor, below).
CW.NO_VENDOR = { [5530] = true }

-- What a vendor pays, as kept: nothing for one a vendor won't take, whatever the game's data says.
function CW.VendorPrice(id, sell)
  if CW.NO_VENDOR[id] or (DB and DB.noVendor and DB.noVendor[id]) then return 0 end
  return sell
end

-- A vendor refused an item: kept, so it never shows as a vendor flip or counts at a vendor's price again.
function CW.NoVendor(id)
  if not (id and DB) then return end
  DB.noVendor = DB.noVendor or {}
  local new = not DB.noVendor[id] and not CW.NO_VENDOR[id]
  DB.noVendor[id] = true
  DB.sellPrices = DB.sellPrices or {}
  DB.sellPrices[id] = 0
  if S.flips then S.flips = nil end
  if new then
    CW.Log("vendor refused %s: kept as not sold to vendors", CW.ItemName(id))
    local say = CW.ItemName(id) .. ": vendors won't buy it, whatever its price says. It's off vendor flips for good."
    CW.Msg(say, "bad")
    CW.Say(say)
  end
  CW.Changed()
end

-- What a vendor pays for one: the game's own figure, kept once it's known (it never changes, and the game forgets
-- items it hasn't shown for a while). nil: not known yet (CW.WantSellPrice asks for it).
function CW.SellPrice(id)
  local known = DB and DB.sellPrices and DB.sellPrices[id]
  if known then return known end
  local sell = C_Item.GetItemInfo and select(11, C_Item.GetItemInfo(id)) or nil
  if sell then sell = CW.VendorPrice(id, sell) end
  if sell and DB then
    DB.sellPrices = DB.sellPrices or {}
    DB.sellPrices[id] = sell
    CW.StackSize(id)   -- kept too, while it's loaded
  end
  return sell
end

-- Vendor prices the game doesn't know yet: asked for a few at a time (all at once, the game drops most), and kept as
-- they come in. done() runs once some have come in and the asking has gone quiet.
local sellQueue, sellQueued, sellWaiting, sellNew, sellDone = {}, {}, {}, 0, {}
local SELL_BATCH = 10   -- asked for each fifth of a second: 50 a second
function CW.WantSellPrice(id, done)
  if not id or sellQueued[id] or (DB and DB.sellPrices and DB.sellPrices[id] and CW.StackSize(id)) then return end
  sellQueued[id] = true
  sellQueue[#sellQueue + 1] = id
  if done then sellDone[done] = true end
end
function CW.SellQueue() return #sellQueue, sellNew end
local function SellArrived(id)
  if not (id and sellWaiting[id]) then return end
  sellWaiting[id] = nil
  local sell = C_Item.GetItemInfo and select(11, C_Item.GetItemInfo(id))
  if sell then
    DB.sellPrices = DB.sellPrices or {}
    if not DB.sellPrices[id] then DB.sellPrices[id] = CW.VendorPrice(id, sell) end
    CW.StackSize(id)   -- kept
    sellNew = sellNew + 1
  end
end
function CW.PumpSellPrices()
  for _ = 1, SELL_BATCH do
    local id = table.remove(sellQueue)
    if not id then break end
    sellQueued[id] = nil
    if not (DB.sellPrices and DB.sellPrices[id] and CW.StackSize(id)) then
      local sell = C_Item.GetItemInfo and select(11, C_Item.GetItemInfo(id))
      if sell then
        DB.sellPrices = DB.sellPrices or {}
        if not DB.sellPrices[id] then DB.sellPrices[id] = CW.VendorPrice(id, sell) end
        CW.StackSize(id)   -- kept
        sellNew = sellNew + 1
      else
        sellWaiting[id] = GetTime()
        if C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
      end
    end
  end
  -- quiet: everything asked for has come or given up (5 seconds): tell whoever's waiting
  local now = GetTime()
  for id, t in pairs(sellWaiting) do if now - t > 5 then sellWaiting[id] = nil end end
  if #sellQueue == 0 and not next(sellWaiting) and next(sellDone) then
    local fns = sellDone
    sellDone = {}
    if sellNew > 0 then
      sellNew = 0
      for fn in pairs(fns) do pcall(fn) end
    end
  end
end
CW.SellArrived = SellArrived
function CW.Count(id, bank) return C_Item.GetItemCount(id, bank and true or false) or 0 end

-- What you bought on the auction house and haven't picked up yet (it comes by mail): { [id] = { n, base, t } }, base
-- being the bag count when bought. Gone once that many reached the bags, the mailbox was read after it, or a day.
-- What Craftwright bought for the route, by item, for this character: { [id] = n }.
function CW.Paid()
  DB.paid = DB.paid or {}
  DB.paid[CW.Char()] = DB.paid[CW.Char()] or {}
  return DB.paid[CW.Char()]
end

-- The profession each bought thing was for: { [id] = skill }, for this character.
function CW.PaidFor()
  DB.paidFor = DB.paidFor or {}
  DB.paidFor[CW.Char()] = DB.paidFor[CW.Char()] or {}
  return DB.paidFor[CW.Char()]
end

function CW.NoteBought(id, n)
  if not (DB and id and n and n > 0) then return end
  local paid = CW.Paid()
  paid[id] = (paid[id] or 0) + n
  if S.prof then CW.PaidFor()[id] = S.prof.skill end
  local char = CW.Char()
  DB.transit = DB.transit or {}
  DB.transit[char] = DB.transit[char] or {}
  local e = DB.transit[char][id]
  if e then e.n, e.t = e.n + n, CW.Now() else DB.transit[char][id] = { n = n, base = CW.Count(id), t = CW.Now() } end
  CW.Log("bought %d x %d: on its way by mail", n, id)
  if CW.Commit then CW.Commit("bought its materials") end
end

-- Marketwright: the auction house, inventory and prices (Marketwright.toc's addon, loaded first).
local function MW() return rawget(_G, "Marketwright") end

-- An item's usual price from Marketwright's history (its scans, guildmates', and other auction addons' saved
-- history), for one with no recent price: nil when it has none.
function CW.Usual(id)
  local mw = MW()
  if not (mw and mw.History) then return nil end
  local ok, usual = pcall(mw.History.Get, id)
  return ok and usual or nil
end

local function MailReadAt()
  local mw = MW()
  if mw and mw.Inventory then return mw.Inventory.MailAt() end
  return nil
end

function CW.InTransit(id)
  local mine = DB and DB.transit and DB.transit[CW.Char()]
  local e = mine and mine[id]
  if not e then return 0 end
  local arrived = CW.Count(id) - e.base
  local mailAt = MailReadAt()
  if arrived >= e.n or CW.Now() - e.t > 86400 or (mailAt and mailAt > e.t) then
    mine[id] = nil
    return 0
  end
  return e.n - math.max(0, arrived)
end

-- What you hold of an item: in your bags, bank and mailbox. The bank is the live count when the client has it, else
-- Marketwright's from your last bank visit; the mailbox is Marketwright's from the last time you opened it, plus what
-- you bought on the auction house since.
function CW.Held(id)
  local bags = CW.Count(id)
  local bank = math.max(0, CW.Count(id, true) - bags)
  local mail = 0
  local mw = MW()
  if mw and mw.Inventory then
    local ok, _, b, m = pcall(mw.Inventory.Has, id)
    if ok then bank, mail = math.max(bank, b or 0), m or 0 end
  end
  mail = mail + CW.InTransit(id)
  return bags, bank, mail
end

function CW.SpellName(spell)
  local n = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(spell)
  if not n and GetSpellInfo then n = GetSpellInfo(spell) end
  return n
end

function CW.RecipeName(spell)
  local r = K.Known.Recipe(spell)
  if r then
    local ok, name = pcall(K.Known.Display, r)
    if ok and name then return name end
  end
  return CW.SpellName(spell) or ("Recipe " .. tostring(spell))
end

function CW.RecipeIcon(spell)
  local r = K.Known.Recipe(spell)
  if r and r.item then return CW.ItemIcon(r.item) end
  if r then
    local ok, _, _, _, icon = pcall(K.Known.Display, r)
    if ok and icon then return icon end
  end
  return CW.ICON.unknown
end

-- A message under the big button for a few seconds: what just happened.
function CW.Msg(text, tone)
  S.msg = { text = text, tone = tone or "dim", untilT = GetTime() + 6 }
  CW.Log("msg: %s", text)
  CW.Changed()
end

-- Something you need to see now: a warning sound, the message in the middle of the screen, and the button flashes.
function CW.Notify(text)
  CW.Msg(text, "warn")
  if UIErrorsFrame then UIErrorsFrame:AddMessage(text, 1, 0.55, 0.15) end
  if PlaySound then pcall(PlaySound, (SOUNDKIT and SOUNDKIT.RAID_WARNING) or 8959) end
  if CW.UI and CW.UI.Flash then CW.UI.Flash() end
end

local dirty = false
function CW.Changed()
  if dirty then return end
  dirty = true
  C_Timer.After(0, function()
    dirty = false
    if CW.UI and CW.UI.Render then CW.UI.Render() end
  end)
end

---------------------------------------------------------------------------------------------------------------------
-- Professions

function CW.Professions()
  local out, seen = {}, {}
  local byLine, byName = {}, {}
  for _, s in ipairs(K.Known.Skills()) do
    byName[s] = s
    local line = HP.Who and HP.Who.SkillLine and HP.Who.SkillLine(s)
    if line then byLine[line] = s end
  end
  local icons = HP.Who and HP.Who.PROFESSION_ICONS or {}
  local function add(skill, rank, max, icon)
    if not skill or seen[skill] then return end
    seen[skill] = true
    out[#out + 1] = { skill = skill, rank = rank, max = max, icon = icon or icons[skill] or CW.ICON.book }
  end
  if GetProfessions and GetProfessionInfo then
    local ok, a, b, c, d, e = pcall(GetProfessions)
    if ok then
      for _, i in pairs({ a, b, c, d, e }) do
        local name, icon, rank, max, _, _, line = GetProfessionInfo(i)
        add(byLine[line] or byName[name], rank, max, icon)
      end
    end
  end
  for _, p in ipairs(K.Known.Professions()) do
    for _, c in ipairs(p.crafters) do
      if c.me and byName[p.skill] then add(p.skill, c.rank, c.max) end
    end
  end
  local open, info = K.Profession.Open()
  if open and type(info) == "table" then
    for _, p in ipairs(out) do
      if p.skill == open then
        if (info.skillLevel or 0) > 0 then p.rank = info.skillLevel end
        if (info.maxSkillLevel or 0) > 0 then p.max = info.maxSkillLevel end
      end
    end
  end
  return out
end

function CW.Profession()
  local list = CW.Professions()
  S.profs = list
  local want = DB.skillBy[CW.Char()]
  for _, p in ipairs(list) do if p.skill == want then return p end end
  local open = K.Profession.Open()
  for _, p in ipairs(list) do if p.skill == open then return p end end
  return list[1]
end

function CW.SetProfession(skill)
  DB.skillBy[CW.Char()] = skill
  CW.Replan()
end

-- The step you're on, once you've acted on it (bought or taken out its materials, crafted it): the plan keeps it
-- until it's done, or another recipe is a quarter cheaper, or it can't be done. Kept across reloads.
function CW.Commit(why)
  local st = S.plan and not S.plan.job and S.plan.steps[1]
  if not (st and S.prof) then return end
  DB.commit = DB.commit or {}
  local c = DB.commit[CW.Char()]
  if c and c.skill == S.prof.skill and c.spell == st.spell then return end
  DB.commit[CW.Char()] = { skill = S.prof.skill, spell = st.spell, make = st.make ~= nil, at = CW.Now() }
  CW.Log("step: on %s now (%s)", CW.RecipeName(st.spell), why or "?")
end

function CW.Committed(skill)
  local c = DB.commit and DB.commit[CW.Char()]
  if c and c.skill == skill then return c end
end

-- A new plan's first step against the last one: when it moves on, the log says why, and when it changes before the
-- last was done, you're told.
function CW.StepChanged(skill, rank, st)
  local last = S.lastStep
  S.lastStep = st and { spell = st.spell, from = st.from, to = st.to, skill = skill } or nil
  local c = CW.Committed(skill)
  if c and not (st and st.spell == c.spell) then DB.commit[CW.Char()] = nil end
  if not (last and st) or last.skill ~= skill or last.spell == st.spell then return end
  local why
  if rank >= last.to then why = "skill " .. rank .. ": done with it"
  elseif c and c.spell == last.spell then why = "a quarter cheaper now, or it can't be done"
  else why = "cheaper now" end
  CW.Log("step: %s (%d-%d) -> %s (%d-%d) at %d: %s", CW.RecipeName(last.spell), last.from, last.to,
    CW.RecipeName(st.spell), st.from, st.to, rank, why)
  -- one you'd started, given up before it was done: say so
  if rank < last.to and c and c.spell == last.spell then
    CW.Msg("Next: " .. CW.RecipeName(st.spell) .. " instead of " .. CW.RecipeName(last.spell) .. " (" .. why .. ").", "warn")
  end
end

-- Make n of something to sell (a row of the profit list): buys or makes the materials, crafts them, and offers to
-- list them at the auction house, the same way a route step does. Its materials made by you come along (make).
function CW.StartJob(row, n)
  local r = K.Known.Recipe(row.spell)
  if not (r and r.skill and n and n > 0) then return end
  -- materials made on the way: the ones making is cheaper for, and the ones you hold the raw materials for
  local make
  for _, m in ipairs(row.mats or {}) do
    local sp = m.from == "make" and m.spell or (row.batch and row.batch.makes[m.id] and m.maker)
    local mr = sp and K.Known.Recipe(sp)
    if mr then
      make = make or {}
      make[m.id] = { spell = sp, per = m.n / math.max(1, mr.makes or 1) }
    end
  end
  DB.job = DB.job or {}
  DB.job[CW.Char()] = { spell = row.spell, skill = r.skill, n = n, done = 0, make = make, at = CW.Now(), learn = row.learn and true or nil }
  DB.jobItems = DB.jobItems or {}
  DB.jobItems[CW.Char()] = DB.jobItems[CW.Char()] or {}
  DB.jobItems[CW.Char()][r.item] = true
  CW.Log("job: make %d x %s", n, CW.ItemName(r.item))
  CW.Msg((row.learn and ("Learning " .. CW.RecipeName(row.spell) .. ", then making ") or "Making ")
    .. n .. " " .. CW.ItemName(r.item) .. " to sell.", "good")
  if not S.prof or S.prof.skill ~= r.skill then CW.SetProfession(r.skill) else CW.Replan() end
  if CW.UI and not CW.UI.Shown() then CW.UI.Show() end
end

function CW.Job() return DB and DB.job and DB.job[CW.Char()] end

-- A recipe to learn from the money list: this character goes and learns it, then makes a day's sales of it. One
-- your other characters would learn says who to log on to.
function CW.LearnForMoney(row)
  if not (row and row.spell) then return end
  local me
  for _, c in ipairs(row.who or {}) do if c.me then me = c end end
  if not me then
    local who = row.who and row.who[1]
    local text = (who and who.name or "Another character") .. " can learn that: log on there to go and learn it"
    CW.Msg(text, "warn")
    if UIErrorsFrame then UIErrorsFrame:AddMessage(text, 1, 0.8, 0.25) end
    return
  end
  local n = CW.Profit.MakeCount(row)
  if not n or n <= 0 then n = math.max(1, row.makes or 1) end
  CW.StartJob(row, n)
end

function CW.StopJob()
  if not CW.Job() then return end
  DB.job[CW.Char()] = nil
  CW.SetIdle(true, "Stopped making it. Nothing planned.")
end

-- Nothing planned (per character, kept across /reload): no leveling route, no trips, the big button and its key idle
-- except at the auction house and the like. Set by stopping a job or a trip by hand; ended by asking to level again
-- (the big button, a new target, /cw level) or by starting something from the money list. The owner, 5 Dec 2026:
-- "when i say i want to clear a route i just want NOTHING on the route".
function CW.Idle() return DB and DB.idle and DB.idle[CW.Char()] or false end
function CW.SetIdle(on, say)
  if not DB then return end
  DB.idle = DB.idle or {}
  DB.idle[CW.Char()] = on and true or nil
  if on and S.route and not (S.plan and S.plan.job) then CW.EndRoute() end
  if not on then S.autoOff = nil end
  CW.Log("nothing planned: %s", on and "on" or "off")
  if say then CW.Msg(say, "dim") end
  CW.Replan()
end

function CW.ProfessionOpen()
  if not S.prof then return false end
  if K.Profession.Open() == S.prof.skill then return true end
  return S.ctx.prof and S.openSkill == S.prof.skill or false
end

-- Opens a profession. quiet: without its window (Blizzard's or Hammerprice's): the frames that listen for
-- TRADE_SKILL_SHOW stop hearing it for this one open (CW.Quiet, below), so the profession is open for crafting with
-- nothing on screen but Craftwright.
function CW.OpenProfession(skill, quiet)
  local line = HP.Who and HP.Who.SkillLine and HP.Who.SkillLine(skill)
  if not line then CW.Msg("Couldn't find " .. skill .. ".", "bad") return end
  if quiet then quiet = CW.Quiet() end
  S.opening = { skill = skill, quiet = quiet, at = GetTime() }
  local ok = C_TradeSkillUI.OpenTradeSkill(line)
  CW.Log("open %s (line %s, %s): %s", skill, tostring(line), quiet and "quiet" or "shown", tostring(ok))
  if not ok then
    S.opening = nil
    CW.Unquiet()
    CW.Msg("Couldn't open " .. skill .. ". Open it from your spellbook.", "bad")
  end
end

-- Closes a profession Craftwright opened without a window (when Craftwright closes and nothing is being made).
function CW.CloseQuiet()
  if S.quietOpen and not S.crafting and S.ctx.prof and C_TradeSkillUI.CloseTradeSkill then
    CW.Log("closing the windowless %s", tostring(S.openSkill))
    C_TradeSkillUI.CloseTradeSkill()
  end
end

---------------------------------------------------------------------------------------------------------------------
-- Prices: our own fresh searches first, then Hammerprice's latest lowest buyout, then its 14-day market value.

-- Items our searches found none of, by auction house: { [id] = when }. Kept across reloads, since Hammerprice's
-- database only changes when a search sees listings.
local function GoneList()
  if not DB then return {} end
  local mw = rawget(_G, "Marketwright")
  local key = (mw and mw.MarketKey) and mw.MarketKey()
    or ((GetRealmName and GetRealmName() or "") .. "-" .. (UnitFactionGroup and UnitFactionGroup("player") or ""))
  DB.gone = DB.gone or {}
  DB.gone[key] = DB.gone[key] or {}
  return DB.gone[key]
end

-- Hammerprice's record of an item (its last lowest, when, how many). It keeps one market for your faction with
-- neutral auction houses' looks mixed in: none of it while at a neutral house, and nothing it noted at one.
function CW.HPRecord(id)
  local ok, rec = pcall(function() return HP.PriceDB.Get(HP:MarketDB(), tostring(id)) end)
  rec = ok and rec or nil
  local mw = rawget(_G, "Marketwright")
  if rec and mw and mw.Neutral and (mw.Neutral() or mw.NeutralVisit(math.max(rec.s or 0, rec.t or 0))) then return nil end
  return rec
end

local function SetBook(id, listings, commodity)
  local list, total = {}, 0
  for _, l in ipairs(listings or {}) do
    if (l.price or 0) > 0 and (l.qty or 0) > 0 then
      list[#list + 1] = { price = l.price, qty = l.qty, own = l.own or nil }
      total = total + l.qty
    end
  end
  table.sort(list, function(a, b) return a.price < b.price end)
  local units, cost = 0, 0
  for _, l in ipairs(list) do
    if units >= 20 then break end
    local take = math.min(l.qty, 20 - units)
    units, cost = units + take, cost + take * l.price
  end
  local old = S.books[id]
  if commodity == nil and old then commodity = old.commodity end
  S.books[id] = { t = CW.Now(), list = list, total = total, unit = units > 0 and cost / units or nil, commodity = commodity }
  GoneList()[id] = total == 0 and CW.Now() or nil
end

-- An item in Marketwright's latest full scan (when Marketwright is installed): lowest each, how many listed, when.
function CW.MarketwrightItem(id)
  local MW = rawget(_G, "Marketwright")
  if not (MW and MW.Item) then return nil end
  local ok, low, listed, _, at = pcall(MW.Item, id)
  if not ok then return nil end
  return low, listed, at
end

-- What one costs on the auction house now: price, freshness ("live", "recent", "old", "none"), when seen.
-- "gone": the latest look found none listed, in the last 12 hours: our own search, or Hammerprice's search or full
-- scan (a full scan sees what's missing too). Then there's no price: an average from days ago doesn't buy anything.
-- Anything seen listed since wins.
function CW.LiveUnit(id)
  local now = CW.Now()
  local b = S.books[id]
  if b and now - b.t < BOOK_FRESH then
    if b.unit then return b.unit, "live", b.t end
    return nil, "gone", b.t
  end
  local rec = CW.HPRecord(id)
  -- Marketwright's latest full scan, when it's newer than anything Hammerprice saw
  local mwLow, mwListed, mwAt = CW.MarketwrightItem(id)
  if mwAt and mwAt >= math.max(rec and rec.s or 0, rec and rec.t or 0, GoneList()[id] or 0) then
    if mwLow and (mwListed or 0) > 0 then
      if now - mwAt < RECENT then return mwLow, "recent", mwAt end
    elseif now - mwAt < GONE then
      return nil, "gone", mwAt
    end
  end
  if rec and rec.s and (rec.q or 0) == 0 and now - rec.s < GONE then return nil, "gone", rec.s end
  local g = GoneList()[id]
  if g and now - g < GONE and not (rec and rec.t and rec.t > g) then return nil, "gone", g end
  if rec and rec.b and rec.t and (rec.q or 0) > 0 and now - rec.t < RECENT then return rec.b, "recent", rec.t end
  if not rec then
    -- never seen at all, and a full scan lately: it isn't listed
    local okM, m = pcall(function() return HP:MarketDB() end)
    local at = okM and type(m) == "table" and m.lastFullScan
    local mwN = rawget(_G, "Marketwright")
    if at and mwN and mwN.Neutral and (mwN.Neutral() or mwN.NeutralVisit(at)) then at = nil end   -- not this house's
    if at and at > 0 and now - at < GONE then return nil, "gone", at end
  end
  return nil, (rec and rec.t) and "old" or "none", rec and rec.t
end

function CW.Vendor(id)
  local v = K.Plan.Vendor(id)
  return v and v > 0 and v or nil
end

-- How fresh a material's price is: kind, when.
function CW.Fresh(id)
  if CW.Vendor(id) then return "vendor" end
  local _, kind, t = CW.LiveUnit(id)
  return kind, t
end

-- What `n` of an item cost to buy now: cost, how many are listed (when known), freshness.
function CW.BuyCost(id, n)
  local v = CW.Vendor(id)
  if v then return v * n, n, "vendor" end
  local b = S.books[id]
  if b and CW.Now() - b.t < BOOK_FRESH then
    local left, cost = n, 0
    for _, l in ipairs(b.list) do
      local take = math.min(left, l.qty)
      cost, left = cost + take * l.price, left - take
      if left <= 0 then break end
    end
    return (n - left) > 0 and cost or nil, n - left, "live"
  end
  local unit, kind = CW.LiveUnit(id)
  if kind == "gone" then return nil, 0, "gone" end
  if not unit then unit = K.Plan.Value(id) end
  return unit and unit * n or nil, nil, kind
end

-- The market for an item, from our search in the last 30 minutes, else Hammerprice's latest scan or search in the
-- last 3 hours: { lowest, listed, t, kind }, or nil when no listing was seen lately.
function CW.Market(id)
  local now = CW.Now()
  local b = S.books[id]
  if b and now - b.t < BOOK_FRESH and b.list[1] then
    return { lowest = b.list[1].price, listed = b.total, t = b.t, kind = "live" }
  end
  local rec = CW.HPRecord(id)
  local mwLow, mwListed, mwAt = CW.MarketwrightItem(id)
  if mwAt and mwAt >= math.max(rec and rec.s or 0, rec and rec.t or 0) then
    if mwLow and (mwListed or 0) > 0 and now - mwAt < RECENT then
      return { lowest = mwLow, listed = mwListed, t = mwAt, kind = "recent" }
    end
    return nil
  end
  if rec and rec.b and (rec.q or 0) > 0 and rec.t and now - rec.t < RECENT then
    return { lowest = rec.b, listed = rec.q, t = rec.t, kind = "recent" }
  end
end

-- What one craft brings back when you sell n of them. Vendor mode: the vendor price. AH mode, the same rules for
-- every item: fewer listed than your minimum (settings), or none seen lately, is no market: the vendor price.
-- Otherwise the lowest listing (less the house's cut) is the price, for as many as sell in a day (CW.Demand) and
-- no more than are listed now; the rest go to a vendor. None selling: the vendor price.
-- Returns each, how ("vendor", "nomarket", "thin", "vendorbetter", "nodemand", "market", "partial"), market, on the
-- AH, n, sold per day, where that's from.
-- The terms for selling an item, by those rules: the AH price (lowest less the cut; nil when the AH isn't where it
-- sells), the vendor price, how many can go at the AH price, how, the market, sold per day, where that's from.
-- How many of something count as a day's sales: what sells a day, rounded, at least one; none under one every two days.
function CW.DaySales(perDay)
  if not perDay then return nil end
  if perDay < 0.5 then return 0 end
  return math.max(1, math.floor(perDay + 0.5))
end

function CW.SaleTerms(id, ah)
  if DB.resale == "keep" and not ah then return nil, 0, 0, "keep" end   -- not selling: the route is what the materials cost
  local vendor = CW.SellPrice(id) or 0
  if DB.resale ~= "ah" and not ah then return nil, vendor, 0, "vendor" end
  local m = CW.Market(id)
  if not m then return nil, vendor, 0, "nomarket" end
  if m.listed < (DB.minListed or 0) then return nil, vendor, 0, "thin", m end
  local low = m.lowest * 0.95
  if low <= vendor then return nil, vendor, 0, "vendorbetter", m end
  local can = m.listed
  local perDay, from = CW.MyDemand(id)
  if DB.listAll then
    -- list them all and wait: every one at the AH price, as long as some sell
    if perDay and perDay <= 0 then return nil, vendor, 0, "nodemand", m, perDay, from end
    return low, vendor, math.huge, "market", m, perDay, from
  end
  if perDay then can = math.min(can, CW.DaySales(perDay)) end
  if can <= 0 then return nil, vendor, 0, "nodemand", m, perDay, from end
  return low, vendor, can, "market", m, perDay, from
end

function CW.Resale(id, n)
  local low, vendor, can, how, m, perDay, from = CW.SaleTerms(id)
  if how == "keep" then return 0, "keep" end
  if not low then return vendor, how, m, 0, n, perDay, from end
  n = math.max(1, n or 20)
  local onAH = math.min(n, can)
  return (onAH * low + (n - onAH) * vendor) / n, onAH < n and "partial" or "market", m, onAH, n, perDay, from
end

---------------------------------------------------------------------------------------------------------------------
-- Demand: how many of a craft sell in a day. From the Hammerprice network's sale rate when its desktop app has written
-- one; else worked out from your own full scans, which Hammerprice keeps (its last few, for that app): a listing with
-- more than 12 hours left that's gone a few hours later was bought, or cancelled. Only the things recipes make are
-- counted, and only between two scans 15 minutes to 11 hours apart (longer, and a listing could have run out).

local DEMAND_KEEP = 14 * 86400   -- scan pairs older than this stop counting
local DEMAND_PAIRS = 24          -- and at most this many are kept

local function MarketKey()
  local ok, key = pcall(function() return HP.Market and HP.Market.Current and HP.Market.Current() end)
  return ok and key or nil
end

local function DemandStore()
  local key = MarketKey()
  if not (DB and key) then return nil end
  DB.demand = DB.demand or {}
  local d = DB.demand[key]
  if not d then d = { pairs = {} } DB.demand[key] = d end
  return d
end

-- Sold per day of an item by your scans, and how many hours of scans that's from. nil without any.
function CW.ScanDemand(id)
  local d = DemandStore()
  if not d or #d.pairs == 0 then return nil end
  local sold, hours = 0, 0
  local now = CW.Now()
  for _, pr in ipairs(d.pairs) do
    if now - pr.t < DEMAND_KEEP then
      hours = hours + pr.hours
      sold = sold + (pr.sold[id] or 0)
    end
  end
  if hours < 1 then return nil end
  return sold / hours * 24, hours
end

-- How many of an item sell in a day: number, where from ("forge", "network" or "scans"), hours watched. nil when
-- unknown. The Forge's figure comes first and, once it has figures for this house, is the only one: an item without
-- enough watching yet has none, not a guess (MW.SoldPerDay). The owner, 6 Dec 2026: "I don't want to keep making
-- these huge sales assumptions when they're clearly not true".
function CW.Demand(id)
  local MWF = rawget(_G, "Marketwright")
  if MWF and MWF.ForgeItems then
    local okF, items = pcall(MWF.ForgeItems)
    if okF and items then
      local okS, pd, hours = pcall(MWF.ForgeSold, id)
      if okS and pd then return pd, "forge", hours end
      return nil
    end
  end
  local ok, cur = pcall(function() return HP.Sources and HP.Sources.Current and HP.Sources.Current(tostring(id)) end)
  if ok and type(cur) == "table" and cur.sold then return cur.sold, "network" end
  local MW = rawget(_G, "Marketwright")
  if MW and MW.SoldPerDay then
    local okM, pd, hours = pcall(MW.SoldPerDay, id)
    if okM and pd then return pd, "scans", hours end
    if okM then return nil end
  end
  local perDay, hours = CW.ScanDemand(id)
  if perDay then return perDay, "scans", hours end
  return nil
end

-- Your share of an item's sales: about 1 in (others selling near the lowest + 1), as the latest full scan saw who sells
-- it; when it didn't say, about a quarter (CW.DEFAULT_SHARE). Returns share, others near the lowest (nil: not known).
-- Set in the settings (DB.marketShare: a quarter, half, all), that's the share, whoever else sells.
CW.DEFAULT_SHARE = 0.25
CW.SHARE_WEIGHT = 10   -- units of sales the starting guess counts for, against what you actually sold
function CW.Share(id)
  local mw = MW()
  local near
  if mw and mw.Item then
    local ok, _, _, _, _, n = pcall(mw.Item, id)
    if ok then near = n end
  end
  if DB and DB.marketShare then return DB.marketShare, near, true end
  local guess = near and 1 / (near + 1) or CW.DEFAULT_SHARE
  local learned, mine, market = CW.LearnedShare(id, guess)
  if learned then return learned, near, nil, mine, market end
  return guess, near
end

-- Your share as your sales show it: of an item, what your characters sold (the auction house's mail) against what
-- the market sold while you were selling it (from your first sale of it in the last 14 days), the starting guess
-- counting for CW.SHARE_WEIGHT units: a few sales move it a little, many a lot. nil when you've sold none.
function CW.LearnedShare(id, guess)
  local mw = MW()
  if not (mw and mw.Inventory and mw.Inventory.Sales and mw.SoldPerDay and mw.Today) then return nil end
  local today = mw.Today()
  local ok, sales = pcall(mw.Inventory.Sales, today - 13, today, true)
  if not ok then return nil end
  local name = CW.ItemName(id)
  local mine, first = 0, nil
  for _, sale in ipairs(sales or {}) do
    if sale.id == id or (name and sale.name == name) then
      mine = mine + (sale.n or 1)
      local d = mw.DayOf and mw.DayOf(sale.t) or math.floor(sale.t / 86400)
      if not first or d < first then first = d end
    end
  end
  if mine <= 0 then return nil end
  local perDay = mw.SoldPerDay(id)
  if not perDay then return nil end
  local market = math.max(mine, perDay * (today - first + 1))
  local share = (mine + CW.SHARE_WEIGHT * guess) / (market + CW.SHARE_WEIGHT)
  return math.max(0.02, math.min(1, share)), mine, market
end

-- How many of yours sell a day: the market's sales a day times your share of them.
function CW.MyDemand(id)
  local perDay, from, hours = CW.Demand(id)
  if not perDay then return nil end
  return perDay * CW.Share(id), from, hours
end

-- What the scans say overall: pairs counted, hours, and the newest scan's time.
function CW.DemandInfo()
  local MW = rawget(_G, "Marketwright")
  if MW and MW.Status then
    local ok, _, _, _, hours, days = pcall(MW.Status)
    if ok then return (hours or 0) > 0 and (days or 0) or 0, hours or 0 end
  end
  local d = DemandStore()
  if not d then return 0, 0 end
  local n, hours, last = 0, 0, nil
  for _, pr in ipairs(d.pairs) do
    if CW.Now() - pr.t < DEMAND_KEEP then n, hours = n + 1, hours + pr.hours last = math.max(last or 0, pr.t) end
  end
  return n, hours, last
end

-- A scan's rows for the items recipes make: { [id] = { count, buyout, timeLeft, ... } }. Yields as it goes.
local function ReadScan(scan, wanted, yield)
  local csv = scan.data
  if scan.encoding == "deflate+base64" then
    local enc = C_EncodingUtil
    if not (enc and enc.DecodeBase64 and enc.DecompressString) then return nil end
    local ok, out = pcall(function() return enc.DecompressString(enc.DecodeBase64(scan.data)) end)
    if not ok or type(out) ~= "string" then return nil end
    csv = out
  elseif scan.encoding ~= "csv" then
    return nil
  end
  if type(csv) ~= "string" then return nil end
  local rows, n = {}, 0
  for key, count, buyout, tl in csv:gmatch("\n(%d+)[%d:%-]*,(%d+),(%d+),%d*,(%d)") do
    local id = tonumber(key)
    if wanted[id] then
      local r = rows[id]
      if not r then r = {} rows[id] = r end
      r[#r + 1], r[#r + 2], r[#r + 3] = tonumber(count), tonumber(buyout), tonumber(tl)
    end
    n = n + 1
    if yield and n % 4000 == 0 then yield() end
  end
  return rows
end

-- One pair of scans: of each item's listings with more than 12 hours left at the first, how many are gone at the
-- second (matched by quantity and buyout).
local function GoneBetween(a, b, hours)
  local sold = {}
  local minTl = hours <= 10 and 3 or 1
  for id, ra in pairs(a) do
    local pool = {}
    local rb = b[id]
    if rb then
      for i = 1, #rb, 3 do
        if rb[i + 2] >= minTl then local k = rb[i] .. ":" .. rb[i + 1] pool[k] = (pool[k] or 0) + 1 end
      end
    end
    local gone = 0
    for i = 1, #ra, 3 do
      if ra[i + 2] == 4 then
        local k = ra[i] .. ":" .. ra[i + 1]
        if (pool[k] or 0) > 0 then pool[k] = pool[k] - 1 else gone = gone + ra[i] end
      end
    end
    if gone > 0 then sold[id] = gone end
  end
  return sold
end

local demandRunning = false
-- Reads the scans not counted yet, a little a frame, then plans again.
function CW.UpdateDemand()
  if demandRunning or not DB or rawget(_G, "Marketwright") then return end   -- Marketwright does it, from its own scans
  local d = DemandStore()
  local exp = HP.export or rawget(_G, "HammerpriceExport")
  if not (d and type(exp) == "table" and type(exp.scans) == "table") then return end
  local key = MarketKey()
  local scans = {}
  for _, sc in ipairs(exp.scans) do
    if sc.market == key and sc.kind == "full" and sc.time and sc.data then scans[#scans + 1] = sc end
  end
  table.sort(scans, function(x, y) return x.time < y.time end)
  local done = {}
  for _, pr in ipairs(d.pairs) do done[pr.id] = true end
  local todo = {}
  for i = 2, #scans do
    local a, b = scans[i - 1], scans[i]
    local hours = (b.time - a.time) / 3600
    local id = tostring(a.id) .. ">" .. tostring(b.id)
    if not done[id] and hours >= 0.25 and hours <= 11 then todo[#todo + 1] = { a = a, b = b, hours = hours, id = id } end
  end
  if #todo == 0 then return end
  local wanted = {}
  for id in pairs(HP.Recipes or {}) do wanted[id] = true end
  demandRunning = true
  CW.Log("demand: reading %d pair(s) of scans", #todo)
  local co = coroutine.create(function()
    local cache = {}
    local function read(sc)
      if cache[sc.id] == nil then cache[sc.id] = ReadScan(sc, wanted, coroutine.yield) or false end
      return cache[sc.id] or nil
    end
    for _, t in ipairs(todo) do
      local a, b = read(t.a), read(t.b)
      if a and b then
        coroutine.yield()
        local sold = GoneBetween(a, b, t.hours)
        table.insert(d.pairs, { id = t.id, t = t.b.time, hours = t.hours, sold = sold })
        CW.Log("demand: %s, %.1f hours", t.id, t.hours)
      end
      cache[t.a.id] = nil   -- each scan is read once more at most
    end
  end)
  local spent, frames = 0, 0   -- for the log: how much of the game's time this took (the lag the owner saw)
  local function step()
    local t0 = debugprofilestop and debugprofilestop() or 0
    repeat
      local ok, err = coroutine.resume(co)
      if not ok then CW.Log("demand error: %s", tostring(err)) break end
    until coroutine.status(co) == "dead" or not debugprofilestop or debugprofilestop() - t0 > 8
    spent, frames = spent + ((debugprofilestop and debugprofilestop() or 0) - t0), frames + 1
    if coroutine.status(co) ~= "dead" then C_Timer.After(0, step) return end
    CW.Log("work: sales from scans took %d ms over %d frames", math.floor(spent + 0.5), frames)
    demandRunning = false
    -- the newest pairs, and none too old
    local keep = {}
    for _, pr in ipairs(d.pairs) do if CW.Now() - pr.t < DEMAND_KEEP then keep[#keep + 1] = pr end end
    table.sort(keep, function(x, y) return x.t < y.t end)
    while #keep > DEMAND_PAIRS do table.remove(keep, 1) end
    d.pairs = keep
    CW.ReplanSoon(0.5)
    local pv = CW.preview
    if pv and not pv.running and CW.UI.PlannerShown and CW.UI.PlannerShown() then CW.PlanAny(pv.skill, pv.from, pv.to) end
  end
  step()
end

-- The price of one, as shown: vendor, else our search or Hammerprice's latest lowest buyout, else its average.
-- Returns price, where it's from ("vendor", "live", "recent", "old", "none"), when it was seen.
function CW.UnitPrice(id)
  local v = CW.Vendor(id)
  if v then return v, "vendor" end
  local unit, kind, t = CW.LiveUnit(id)
  if unit then return unit, kind, t end
  if kind == "gone" then return nil, "gone", t end
  local avg = CW.Usual(id) or K.Plan.Value(id)
  if avg then return avg, "old", t end
  return nil, "none", t
end

-- The listings buying n would take, cheapest first, from our last search: { {qty, price} }, total, how many listed,
-- when searched. nil when there's no search from the last 30 minutes.
function CW.BuyLadder(id, n)
  local b = S.books[id]
  if not (b and CW.Now() - b.t < BOOK_FRESH) then return nil end
  local out, left, total = {}, n, 0
  for _, l in ipairs(b.list) do
    if left <= 0 then break end
    local take = math.min(left, l.qty)
    if #out > 0 and out[#out].price == l.price then out[#out].qty = out[#out].qty + take
    else out[#out + 1] = { qty = take, price = l.price } end
    total, left = total + take * l.price, left - take
  end
  return out, total, b.total, b.t
end

-- What a route step spends: one line per material, with the made ones' raw materials under them.
-- { lines = { {id, qty, owned, buy, unit, kind, t, cost, made, crafts, indent} }, buy (total to buy), back (what
-- the crafts sell back for), crafts }
-- held: what earlier steps of the same route already use of what you have (CW.PlanMoney), so it isn't counted twice.
function CW.StepBreakdown(st, held)
  local r = K.Known.Recipe(st.spell)
  local out = { lines = {}, buy = 0, back = 0, crafts = math.ceil(st.crafts - 1e-9), unpriced = false }
  if not r then return out end
  local n = out.crafts
  held = held or {}
  local function add(id, qty, indent)
    local bags, bank, mail = CW.Held(id)
    local have = (bags + bank + mail) - (held[id] or 0)
    local owned = math.max(0, math.min(have, qty))
    held[id] = (held[id] or 0) + owned
    local unit, kind, t = CW.UnitPrice(id)
    local buy = qty - owned
    local cost, listed = 0, nil
    if buy > 0 then
      -- what buying them costs now: up the listings when we searched, else the price each times how many
      local c, l = CW.BuyCost(id, buy)
      cost, listed = c, l
      if cost and buy > 0 then unit = cost / math.max(1, l or buy) end
      if not cost then out.unpriced = true end
    end
    out.lines[#out.lines + 1] = { id = id, qty = qty, owned = owned, buy = buy, unit = unit, kind = kind, t = t,
                                  cost = cost, listed = listed, indent = indent }
    out.buy = out.buy + (cost or 0)
  end
  for i = 1, #r.reagents, 2 do
    local id, qty = r.reagents[i], r.reagents[i + 1] * n
    local mk = st.make and st.make[id]
    local ir = mk and K.Known.Recipe(mk.spell)
    if ir then
      local crafts = math.ceil(mk.per * n - 1e-9)
      out.lines[#out.lines + 1] = { id = id, qty = qty, made = mk.spell, crafts = crafts }
      for j = 1, #ir.reagents, 2 do add(ir.reagents[j], ir.reagents[j + 1] * crafts, true) end
    else
      add(id, qty)
    end
  end
  if r.item then
    local made = math.floor(n * (r.makes or 1) + 0.5)   -- a range (1-5) counts as its middle
    local each, how, m, onAH, _, perDay, from = CW.Resale(r.item, made)
    local vendor = CW.SellPrice(r.item) or 0
    -- what sells at the AH counts at your share (ahTrust), never under what a vendor pays: as the route is planned
    local trust = DB.ahTrust or 1
    if (onAH or 0) > 0 and trust < 1 then
      local low = (each * made - (made - onAH) * vendor) / onAH
      each = (onAH * math.max(vendor, low * trust) + (made - onAH) * vendor) / made
      out.backTrust = trust
    end
    out.back = math.floor(each * made)
    out.backHow, out.backMarket, out.backOnAH, out.backMade, out.backVendor = how, m, onAH, made, vendor
    out.backPerDay, out.backFrom = perDay, from
  end
  return out
end

-- A route's money, step by step in its order, the one set of figures every window shows: whole crafts, what you
-- have used first (by the first step that needs it), what buying the rest costs now, what the crafts bring back.
-- Each step gets st.bd (its breakdown, with learn, the recipes to learn, and net = buy + learn - back); the plan gets
-- plan.money, the totals ({ buy, learn, back, net, unpriced = steps with a price missing }).
function CW.PlanMoney(plan)
  if not plan then return nil end
  local held, tot = {}, { buy = 0, learn = 0, back = 0, net = 0, unpriced = 0 }
  for _, st in ipairs(plan.steps or {}) do
    local b = CW.StepBreakdown(st, held)
    b.learn = st.learnCost or 0
    b.net = b.buy + b.learn - b.back
    st.bd = b
    tot.buy, tot.learn, tot.back, tot.net = tot.buy + b.buy, tot.learn + b.learn, tot.back + b.back, tot.net + b.net
    if b.unpriced then tot.unpriced = tot.unpriced + 1 end
  end
  plan.money = tot
  return tot
end

-- One step's figures: from its route's last CW.PlanMoney, else worked out on its own.
function CW.StepMoney(st)
  if st.bd then return st.bd end
  local b = CW.StepBreakdown(st)
  b.learn = st.learnCost or 0
  b.net = b.buy + b.learn - b.back
  return b
end

-- Runs fn with the plan pricing from CW.LiveUnit, and without the recipes you skipped.
-- What a profession makes that none of its recipes use: the crafts you sell, not the materials you make.
local outputsBySkill = {}
local function Outputs(skill)
  if outputsBySkill[skill] then return outputsBySkill[skill] end
  local made, used = {}, {}
  for _, r in ipairs(K.Known.Recipes(skill)) do
    if r.item then made[r.item] = true end
    for i = 1, #(r.reagents or {}), 2 do used[r.reagents[i]] = true end
  end
  for id in pairs(used) do made[id] = nil end
  outputsBySkill[skill] = made
  return made
end
CW.Outputs = Outputs

local function WithPrices(skill, fn)
  local P, Kn = K.Plan, K.Known
  local value, recipes, vendor = P.Value, Kn.Recipes, P.Vendor
  local crafts = skill and Outputs(skill) or {}
  P.Value = function(id)
    -- a craft you sell is valued by CW.Resale, never by its listings
    if crafts[id] then return nil end
    local v, kind = CW.LiveUnit(id)
    if kind == "gone" then return nil end   -- none listed: can't be bought there
    if not v then v = CW.Usual(id) or value(id) end
    return v
  end
  local ok, a = pcall(fn)
  P.Value, Kn.Recipes, P.Vendor = value, recipes, vendor
  if not ok then
    CW.Log("error: %s", tostring(a))
    return nil, a
  end
  return a
end

---------------------------------------------------------------------------------------------------------------------
-- The plan

local function Learner(skill)
  for _, l in ipairs(K.Level.Learners(skill)) do if l.me then return l end end
end

function CW.Replan()
  if not DB then return end
  S.plan, S.err, S.errText = nil, nil, nil
  local p = CW.Profession()
  S.prof = p
  if not p then S.err = "noprof" CW.Changed() return end
  local skill = p.skill
  local l = Learner(skill)
  S.learner = l
  if not l then S.err = "unread" CW.Changed() return end
  local known = {}
  for k, v in pairs(l.known or {}) do known[k] = v end
  for k in pairs(DB.learned[CW.Char()] or {}) do known[k] = true end
  local rank = p.rank or l.rank or 1
  local max = p.max or l.max or rank
  S.rank, S.max = rank, max
  local target = DB.target[skill] or max
  S.target = target
  local base = DB.base[skill]
  if not base or base.to ~= target or rank < base.from then
    base = { from = rank, to = target }
    DB.base[skill] = base
  end
  S.base = base.from
  S.planRank = rank
  -- making something to sell (from the profit list): that's the plan until it's made
  local job = DB.job and DB.job[CW.Char()]
  if job and job.skill == skill then
    local r = K.Known.Recipe(job.spell)
    local left = job.n - (job.done or 0)
    if r and left > 0 then
      local crafts = math.ceil(left / math.max(1, r.makes or 1))
      local step = { spell = job.spell, from = rank, to = rank, crafts = crafts, make = job.make, job = true,
                     spend = 0, back = 0, learnCost = 0 }
      -- a recipe from the money list's ones to learn: learning it is the first stop
      local li
      local knows = not job.learn or known[job.spell] or (HP.RecipeAuto or {})[job.spell]
      if not knows then li = CW.LearnInfo(job.spell) end
      if li then step.learn, step.learnCost = li.src, li.cost end
      if knows or li then
        S.plan = { steps = { step }, cost = 0, crafts = crafts, reached = rank, job = true }
        if CW.PreviewFollow then CW.PreviewFollow() end
        CW.Changed()
        return
      end
      DB.job[CW.Char()] = nil
      CW.Msg("Can't learn " .. CW.RecipeName(job.spell) .. " from here. Back to leveling.", "bad")
      r = nil
    end
    DB.job[CW.Char()] = nil
    if r then CW.Msg("Made " .. math.max(job.done or 0, job.n) .. " " .. CW.ItemName(r.item) .. ". List them at the auction house.", "good") end
  end
  if CW.Idle() then
    S.plan = { steps = {}, cost = 0, crafts = 0, reached = rank, idle = true }
    if CW.PreviewFollow then CW.PreviewFollow() end
    CW.Changed()
    return
  end
  local to = math.min(target, max)
  if rank >= to then
    S.plan = { steps = {}, cost = 0, crafts = 0, reached = rank, done = true }
    if CW.PreviewFollow then CW.PreviewFollow() end
    CW.Changed()
    return
  end
  -- what you hold of every material this profession uses: bags, bank and mailbox
  local owned = {}
  for _, r in ipairs(K.Known.Recipes(skill)) do
    for i = 1, #(r.reagents or {}), 2 do
      local id = r.reagents[i]
      if owned[id] == nil then
        local bags, bank, mail = CW.Held(id)
        owned[id] = bags + bank + mail
      end
    end
  end
  S.planOwned = owned
  -- of that, what Craftwright bought for the route (no more than you still hold: the rest was used)
  local paidRec = CW.Paid()
  local free, paid = {}, {}
  for id, n in pairs(owned) do
    local p = math.min(paidRec[id] or 0, n)
    if (paidRec[id] or 0) > n then paidRec[id] = n > 0 and n or nil end
    free[id], paid[id] = n - p, p > 0 and p or nil
  end
  -- (the plan counts each craft's sales as it goes: once a day's worth are made, the rest are worth the vendor price)
  local plan, err = WithPrices(skill, function()
    return CW.Build(skill, rank, to, { known = known, learn = DB.learn, sell = true, make = DB.makeOwn,
                                       skip = DB.skip[skill], owned = free, paid = paid, stick = CW.Committed(skill) })
  end)
  S.owned = owned
  if plan then CW.StepChanged(skill, rank, plan.steps[1]) end
  if not plan then S.err, S.errText = "plan", tostring(err) end
  S.plan = plan
  -- the last route, saved so it can be read from the SavedVariables file when something looks off
  local saved = { skill = skill, from = rank, to = to, learn = DB.learn, resale = DB.resale, at = date("%Y-%m-%d %H:%M"),
                  cost = plan and plan.cost, steps = {} }
  for _, st in ipairs(plan and plan.steps or {}) do
    local extra = ""
    for _, m in pairs(st.make or {}) do extra = extra .. " +makes " .. CW.RecipeName(m.spell) .. " x" .. (st.subCrafts or 0) end
    for _, l in ipairs(CW.StepLearns(st)) do extra = extra .. " learn:" .. CW.RecipeName(l.spell) .. "(" .. (l.src.kind or "?") .. ")" end
    saved.steps[#saved.steps + 1] = string.format("%d-%d %s x%d %s%s", st.from, st.to, CW.RecipeName(st.spell),
      math.ceil(st.crafts - 1e-9), st.cost and CW.Money(st.cost) or "?", extra)
  end
  DB.lastRoute = saved
  CW.Log("plan %s %d->%d: %s steps, cost %s", skill, rank, to, plan and #plan.steps or "no",
    plan and CW.Money(plan.cost) or "-")
  if CW.PreviewFollow then CW.PreviewFollow() end
  CW.Changed()
end

---------------------------------------------------------------------------------------------------------------------
-- Planning any profession: the cheapest route from one skill to another with your settings (crafts go to Vendor, AH
-- or Keep; craft your own materials; learn recipes; the recipes you skipped for it), as if you knew only what you
-- know now: nothing, for a profession you don't have. Worked out a few points a frame, so the game doesn't stall.

-- Every profession with recipes: { skill, rank, max, icon } (rank and max when you have it).
function CW.PlanSkills()
  local have = {}
  for _, p in ipairs(S.profs or CW.Professions()) do have[p.skill] = p end
  local icons = HP.Who and HP.Who.PROFESSION_ICONS or {}
  local out = {}
  for _, skill in ipairs(K.Known.Skills()) do
    local p = have[skill]
    out[#out + 1] = { skill = skill, rank = p and p.rank, max = p and p.max, icon = (p and p.icon) or icons[skill] or CW.ICON.book }
  end
  return out
end

CW.preview = nil   -- { skill, from, to, have, running, s, plan, err, sig }

-- The settings a plan depends on, as one string: a change means planning again.
local function SettingsSig(skill)
  local n = 0
  for _ in pairs(DB.skip[skill] or {}) do n = n + 1 end
  return table.concat({ tostring(DB.resale), tostring(DB.minListed), tostring(DB.makeOwn), tostring(DB.learn), tostring(DB.listAll),
                        tostring(DB.ahTrust), n }, "|")
end

-- The planner follows the settings: changed since it planned, it plans again.
function CW.PreviewFollow()
  local pv = CW.preview
  if not pv or pv.running or not (CW.UI.PlannerShown and CW.UI.PlannerShown()) then return end
  if pv.sig ~= SettingsSig(pv.skill) then CW.PlanAny(pv.skill, pv.from, pv.to) end
end

function CW.PlanAny(skill, from, to)
  if not (skill and DB) then return end
  from = math.max(1, math.floor(tonumber(from) or 1))
  to = math.floor(tonumber(to) or 300)
  if to <= from then to = from + 1 end
  local l = Learner(skill)
  local known = {}
  for k, v in pairs(l and l.known or {}) do known[k] = v end
  if l then for k in pairs(DB.learned[CW.Char()] or {}) do known[k] = true end end
  local owned = {}
  for _, r in ipairs(K.Known.Recipes(skill)) do
    for i = 1, #(r.reagents or {}), 2 do
      local id = r.reagents[i]
      if owned[id] == nil then
        local bags, bank, mail = CW.Held(id)
        owned[id] = bags + bank + mail
      end
    end
  end
  local pv = { skill = skill, from = from, to = to, have = l ~= nil, running = true, s = from, progress = {},
               sig = SettingsSig(skill) }
  CW.preview = pv
  -- a profession you don't have can only be done with recipes you learn
  local learn = DB.learn or not l
  local co = coroutine.create(function()
    pv.plan = CW.Build(skill, from, to, { known = known, learn = learn, sell = true, make = DB.makeOwn, skip = DB.skip[skill],
                                          owned = owned, yield = true, progress = pv.progress })
  end)
  CW.Log("plan any: %s %d->%d (learn %s)", skill, from, to, tostring(learn))
  local spent, frames = 0, 0
  local function step()
    if CW.preview ~= pv then return end
    local t0 = debugprofilestop and debugprofilestop() or 0
    repeat
      local _, err = WithPrices(skill, function()
        local ok, e = coroutine.resume(co)
        if not ok then error(e, 0) end
      end)
      if err then pv.err = tostring(err) end
      pv.s = pv.progress.s or pv.s
    until coroutine.status(co) == "dead" or not debugprofilestop or debugprofilestop() - t0 > 12
    spent, frames = spent + ((debugprofilestop and debugprofilestop() or 0) - t0), frames + 1
    if coroutine.status(co) == "dead" then
      pv.running = false
      local plan = pv.plan
      CW.Log("plan any: %s %d->%d: %s steps, cost %s", skill, from, to, plan and #plan.steps or "no",
        plan and CW.Money(plan.cost) or "-")
      CW.Log("work: the plan took %d ms over %d frames", math.floor(spent + 0.5), frames)
    else
      C_Timer.After(0, step)
    end
    if CW.UI.RenderPlanner then CW.UI.RenderPlanner() end
  end
  step()
end

-- Skips a recipe as a step in the planned profession, and plans it again.
function CW.PreviewSkip(spell)
  local pv = CW.preview
  if not (pv and spell) then return end
  DB.skip[pv.skill] = DB.skip[pv.skill] or {}
  DB.skip[pv.skill][spell] = true
  if S.prof and S.prof.skill == pv.skill then CW.Replan() end
  CW.PlanAny(pv.skill, pv.from, pv.to)
end

function CW.PreviewUnskip()
  local pv = CW.preview
  if not pv then return end
  DB.skip[pv.skill] = nil
  if S.prof and S.prof.skill == pv.skill then CW.Replan() end
  CW.PlanAny(pv.skill, pv.from, pv.to)
end

-- The planned profession's items to search at the auction house: materials, recipe items, and (AH mode) the crafts.
function CW.PreviewItems()
  local pv = CW.preview
  local ids, seen = {}, {}
  local function add(id)
    if not id or seen[id] or CW.Vendor(id) then return end
    seen[id] = true
    ids[#ids + 1] = id
  end
  for _, st in ipairs(pv and pv.plan and pv.plan.steps or {}) do
    local r = K.Known.Recipe(st.spell)
    for j = 1, #(r and r.reagents or {}), 2 do
      local mk = st.make and st.make[r.reagents[j]]
      local ir = mk and K.Known.Recipe(mk.spell)
      if ir then for k = 1, #ir.reagents, 2 do add(ir.reagents[k]) end else add(r.reagents[j]) end
    end
    if r and DB.resale == "ah" then add(r.item) end
    for _, l in ipairs(CW.StepLearns(st)) do if l.src.item then add(l.src.item) end end
  end
  return ids
end

function CW.SearchPreview()
  if not S.ctx.ah or S.refresh or not CW.preview then return end
  local ids = CW.PreviewItems()
  while #ids > 40 do table.remove(ids) end
  if #ids == 0 then return end
  S.refresh = { queue = ids, total = #ids, done = 0, preview = true }
  CW.Log("refresh %d items for the planned %s", #ids, CW.preview.skill)
  CW.Changed()
end

-- Every item whose price the route depends on: materials, recipe items to buy, and (AH mode) the crafts.
-- Everything the route buys or prices; materialsOnly: just what it uses up (not what it makes to sell).
function CW.RouteItems(materialsOnly)
  local set = {}
  for _, st in ipairs(S.plan and S.plan.steps or {}) do
    local r = K.Known.Recipe(st.spell)
    for i = 1, #(r and r.reagents or {}), 2 do set[r.reagents[i]] = true end
    for _, m in pairs(st.make or {}) do
      local ir = K.Known.Recipe(m.spell)
      for i = 1, #(ir and ir.reagents or {}), 2 do set[ir.reagents[i]] = true end
    end
    if r and r.item and DB.resale == "ah" and not materialsOnly then set[r.item] = true end
    for _, l in ipairs(CW.StepLearns(st)) do if l.src.item then set[l.src.item] = true end end
  end
  return set
end

-- New prices: re-plan once they stop arriving (a refresh re-plans itself when it's done).
local replanAt
function CW.ReplanSoon(delay)
  local at = GetTime() + (delay or 2)
  if replanAt and replanAt >= at then return end
  replanAt = at
  C_Timer.After(delay or 2, function()
    if not replanAt or GetTime() < replanAt then return end
    replanAt = nil
    if S.refresh or S.crafting or S.quote or S.offer then CW.ReplanSoon(2) return end
    CW.Log("prices changed: re-planning")
    CW.Replan()
  end)
end

local function PriceIn(id)
  if not CW.ready or S.refresh then return end
  if CW.RouteItems()[id] then CW.ReplanSoon(2) end
end

function CW.SetTarget(n)
  if not (S.prof and n) then return end
  n = math.floor(n)
  if n < 1 then n = 1 end
  DB.target[S.prof.skill] = n
  if CW.Idle() then CW.SetIdle(false) else CW.Replan() end
end

function CW.Skip(spell)
  if not (S.prof and spell) then return end
  local c = DB.commit and DB.commit[CW.Char()]
  if c and c.spell == spell then DB.commit[CW.Char()] = nil end
  DB.skip[S.prof.skill] = DB.skip[S.prof.skill] or {}
  DB.skip[S.prof.skill][spell] = true
  CW.Msg("Skipped " .. CW.RecipeName(spell) .. " as a step. Settings can bring it back.")
  CW.Replan()
end

function CW.SkipCount()
  local n = 0
  for _ in pairs(S.prof and DB.skip[S.prof.skill] or {}) do n = n + 1 end
  return n
end

function CW.Unskip()
  if S.prof then DB.skip[S.prof.skill] = nil end
  CW.Replan()
end

---------------------------------------------------------------------------------------------------------------------
-- The next step: what it needs, what you have, how much your bags hold

-- Room in the bags for what a recipe makes, in crafts: free slots, plus room in stacks of it already there.
function CW.CraftRoom(r)
  if not r.item then return math.huge end
  local stack = CW.StackSize(r.item) or 1
  local free, partial = 0, 0
  for bag = 0, NUM_BAG_SLOTS or 4 do
    local n, family = C_Container.GetContainerNumFreeSlots(bag)
    if n and (family or 0) == 0 then free = free + n end
    for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
      local info = C_Container.GetContainerItemInfo(bag, slot)
      if info and info.itemID == r.item then partial = partial + math.max(0, stack - (info.stackCount or 1)) end
    end
  end
  return math.floor((free * stack + partial) / math.max(1, r.makes or 1))
end

function CW.Current()
  local plan = S.plan
  local st = plan and plan.steps[1]
  local r = st and K.Known.Recipe(st.spell)
  if not r then return nil end
  local c = { step = st, recipe = r, spell = st.spell, need = math.max(1, math.ceil(st.crafts - 1e-9)),
              mats = {}, buys = {}, subs = {}, bank = {}, canMake = math.huge }
  -- skill-ups that come by chance can take more crafts than the average: get enough for about 5 times in 6, so a
  -- few unlucky crafts don't mean another trip for 3 more
  c.get = math.max(c.need, math.ceil(st.crafts + math.sqrt(st.var or 0) - 1e-9))
  c.spare = c.get - c.need
  WithPrices(S.prof.skill, function()
    for i = 1, #r.reagents, 2 do
      local id, per = r.reagents[i], r.reagents[i + 1]
      local have = CW.Count(id)
      local total = per * c.need
      local unit, kind, sub = K.Plan.Source(id)
      local mk = st.make and st.make[id]
      if mk then kind, sub = "craft", mk.spell end
      local _, bank, mail = CW.Held(id)
      local m = { id = id, per = per, total = total, have = have, bank = bank, mail = mail,
                  short = math.max(0, total - have), get = math.max(0, per * c.get - have), unit = unit, kind = kind, sub = sub }
      c.mats[#c.mats + 1] = m
      c.canMake = math.min(c.canMake, math.floor(have / per))
    end
    for _, m in ipairs(c.mats) do
      if m.get > 0 then
        local fromBank = math.min(m.bank, m.get)
        if fromBank > 0 then c.bank[#c.bank + 1] = { id = m.id, n = fromBank, where = "bank" } end
        local fromMail = math.min(m.mail, m.get - fromBank)
        if fromMail > 0 then c.bank[#c.bank + 1] = { id = m.id, n = fromMail, where = "mail" } end
        local left = m.get - fromBank - fromMail
        local sr = m.kind == "craft" and m.sub and K.Known.Recipe(m.sub)
        if left > 0 and sr then
          local sc = { spell = m.sub, recipe = sr, n = math.ceil(left / math.max(1, sr.makes or 1)), forItem = m.id,
                       canMake = math.huge }
          for i = 1, #sr.reagents, 2 do
            local id, per = sr.reagents[i], sr.reagents[i + 1]
            local have = CW.Count(id)
            sc.canMake = math.min(sc.canMake, math.floor(have / per))
            local short = per * sc.n - have
            if short > 0 then
              local _, bank, mail = CW.Held(id)
              local fromBank = math.min(bank, short)
              if fromBank > 0 then c.bank[#c.bank + 1] = { id = id, n = fromBank, where = "bank" } end
              local fromMail = math.min(mail, short - fromBank)
              if fromMail > 0 then c.bank[#c.bank + 1] = { id = id, n = fromMail, where = "mail" } end
              short = short - fromBank - fromMail
              if short > 0 then
                local unit, kind = K.Plan.Source(id)
                c.buys[#c.buys + 1] = { id = id, n = short, kind = kind, unit = unit }
              end
            end
          end
          c.subs[#c.subs + 1] = sc
        elseif left > 0 then
          c.buys[#c.buys + 1] = { id = m.id, n = left, kind = m.kind, unit = m.unit, spare = math.min(left, m.per * c.spare) }
        end
      end
    end
  end)
  c.room = CW.CraftRoom(r)
  c.batch = math.max(0, math.min(c.need, c.canMake, c.room))
  c.chance = K.Level.Chance(st.spell, S.rank)
  c.difficulty = K.Known.DifficultyAt(st.spell, S.rank)
  return c
end

---------------------------------------------------------------------------------------------------------------------
-- Selling what you crafted (at a vendor)

-- Crafts made by this character that are in the bags, aren't used by a later step, and aren't worth clearly more
-- on the auction house: { list = { {bag, slot, id, n, value} }, count, value, kept }.
function CW.Sellable()
  local made = DB.made[CW.Char()] or {}
  local keep = {}
  for id in pairs(CW.RouteItems(true)) do keep[id] = true end
  local left, list = {}, {}
  for id, n in pairs(made) do
    left[id] = n
    list[id] = CW.KeepForAH(id)   -- held back for the auction house: a day's sales (or all of them), whole stacks
  end
  local out = { list = {}, count = 0, value = 0, kept = 0 }
  for bag = 0, NUM_BAG_SLOTS or 4 do
    for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
      local info = C_Container.GetContainerItemInfo(bag, slot)
      local id = info and info.itemID
      local n = info and (info.stackCount or 1) or 0
      if id and (left[id] or 0) >= n and not info.isLocked and not keep[id] and (info.quality or 1) < 4 then
        local sell = CW.SellPrice(id) or 0
        if sell <= 0 then
          -- nothing a vendor pays for
        elseif list[id] > 0 then
          list[id] = list[id] - n
          out.kept = out.kept + n
        else
          left[id] = left[id] - n
          out.list[#out.list + 1] = { bag = bag, slot = slot, id = id, n = n, value = sell * n }
          out.count, out.value = out.count + n, out.value + sell * n
        end
      end
    end
  end
  return out
end

---------------------------------------------------------------------------------------------------------------------
-- Listing crafts on the auction house, in AH mode. A day's sales (what the plan counts at the AH price), less what
-- you have up already, with the rest going to a vendor; or, with "list them all" on, every one, however many days
-- that takes. Just under the lowest listing, or level with it when the lowest is yours; never below what a vendor
-- pays once the house takes its cut.

local LIST_FRESH = 300   -- a price search this recent is good enough to list at

-- A search or purchase can go out now (defined before anything at the house that uses it).
local function AHReady() return S.ctx.ah and MW() and MW().AH.Ready() end

-- Worth the auction house over a vendor: the AH price less the cut is half as much again as a vendor pays, and 5s more.
local function WorthListing(ah, sell) return ah * 0.95 >= sell * 1.5 and ah * 0.95 - sell >= 500 end

-- What to list of a craft: { id, n, have, up, perDay, vendor } or nil.
-- How many of a craft to hold for the auction house rather than sell to a vendor (AH mode, or made to sell): all of
-- them when listing them all, or while how many sell a day isn't known yet; else a day's sales, less what you have
-- up. None when its AH price (the latest seen, or its usual one: an old price is fine for this) isn't clearly worth
-- more than a vendor pays, when none sell, or when fewer are listed than your minimum.
function CW.KeepForAH(id)
  local job = DB.jobItems and DB.jobItems[CW.Char()] and DB.jobItems[CW.Char()][id]
  if DB.resale ~= "ah" and not job then return 0 end
  local vendor = CW.SellPrice(id) or 0
  local price = CW.LiveUnit(id) or CW.Usual(id) or K.Plan.Value(id)
  if not price or not WorthListing(price, vendor) then return 0 end
  local m = CW.Market(id)
  if m and m.listed < (DB.minListed or 0) then return 0 end
  local perDay = CW.MyDemand(id)
  if perDay and perDay <= 0 then return 0 end
  if DB.listAll or not perDay then return math.huge end
  local mw = MW()
  local up = mw and mw.AH and mw.AH.Listed and mw.AH.Listed(id) or 0
  return math.max(0, CW.DaySales(perDay) - up)
end

-- What to list of a craft: { id, n, have, up, perDay, vendor } or nil.
function CW.ToList(id)
  local keep = CW.KeepForAH(id)
  local have = CW.Count(id)
  local n = math.min(have, keep)
  if n <= 0 then return nil end
  local mw = MW()
  local up = mw and mw.AH and mw.AH.Listed and mw.AH.Listed(id) or 0
  return { id = id, n = n, have = have, up = up, perDay = CW.MyDemand(id), vendor = CW.SellPrice(id) or 0 }
end

-- Crafts waiting to be listed: how many in all, and the first.
function CW.ToListCount()
  local n, first = 0, nil
  for _, t in ipairs(CW.Listables()) do n = n + t.n first = first or t end
  return n, first
end

-- Every craft in your bags to list.
function CW.Listables()
  local out = {}
  for id in pairs(DB.made[CW.Char()] or {}) do
    local t = CW.ToList(id)
    if t then out[#out + 1] = t end
  end
  table.sort(out, function(a, b) return a.id < b.id end)
  return out
end

-- The price to list at: nil without a search in the last few minutes; false when undercutting would go under what
-- a vendor pays. Also the lowest listing, and whether it's yours.
function CW.ListPrice(t)
  local b = S.books[t.id]
  if not (b and CW.Now() - b.t < LIST_FRESH) then return nil end
  local first = b.list[1]
  if not first then return nil end
  local mw = MW()
  local unit = first.own and first.price or (first.price - mw.AH.Step(t.id, b.commodity))
  unit = mw.AH.PostPrice(t.id, unit, b.commodity)
  if unit * 0.95 < t.vendor then return false, first.price, first.own end
  return unit, first.price, first.own
end

function CW.CheckListPrice(id)
  if not AHReady() or S.checking then return end
  S.checking = { id = id, at = GetTime() }
  MW().AH.Search(id)
  CW.Changed()
end

function CW.ListNow(t, unit)
  if S.listing or not S.ctx.ah then return end
  local ok, why = MW().AH.Post(t.id, t.n, unit)
  if not ok then CW.Msg(why or "Couldn't list it.", "bad") return end
  S.listing = { id = t.id, n = t.n, unit = unit, at = GetTime(), confirm = ok == "confirm" or nil, leftover = t.leftover }
  CW.Changed()
end

function CW.ConfirmList()
  local l = S.listing
  if not (l and l.confirm) then return end
  local ok, why = MW().AH.ConfirmPost()
  if not ok then CW.Msg(why or "Couldn't list it.", "bad") return end
  l.confirm, l.at = nil, GetTime()
  CW.Changed()
end

local function Listed(id, n)
  local l = S.listing
  if not (l and l.id == id) then return end
  S.listing = nil
  local made = DB.made[CW.Char()]
  if made and made[id] then
    made[id] = math.max(0, made[id] - n)
    if made[id] == 0 then made[id] = nil end
  end
  if l.leftover and CW.Paid()[id] then
    local paid = CW.Paid()
    paid[id] = paid[id] - n > 0 and paid[id] - n or nil
  end
  CW.AHDone(l.leftover and "sell" or "list", id, n)
  CW.Msg("Listed " .. n .. " " .. CW.ItemName(id) .. " at " .. CW.Money(l.unit) .. " each.", "good")
  CW.Changed()
end

function CW.SellNow()
  if not S.ctx.merchant or S.selling then return end
  local s = CW.Sellable()
  if #s.list == 0 then return end
  S.selling = { queue = s.list, total = #s.list, done = 0, value = 0, items = 0 }
end

local function PumpSelling()
  local s = S.selling
  if not s then return end
  if not S.ctx.merchant then S.selling = nil CW.Msg("The vendor closed.", "bad") return end
  local made = DB.made[CW.Char()] or {}
  for _ = 1, 6 do
    local e = table.remove(s.queue, 1)
    if not e then
      S.selling = nil
      CW.Msg("Sold " .. s.items .. (s.flips and " vendor flips" or " crafted items") .. " for " .. CW.Money(s.value) .. ".", "good")
      return
    end
    local info = C_Container.GetContainerItemInfo(e.bag, e.slot)
    if info and info.itemID == e.id and not info.isLocked then
      C_Container.UseContainerItem(e.bag, e.slot)
      s.value, s.items = s.value + e.value, s.items + e.n
      if not e.flip then
        made[e.id] = math.max(0, (made[e.id] or 0) - e.n)
        if made[e.id] == 0 then made[e.id] = nil end
      end
    end
    s.done = s.done + 1
  end
  CW.Changed()
end

---------------------------------------------------------------------------------------------------------------------
-- The bank: take out what the next step needs (whole stacks, so a little extra can come along)

function CW.BankIDs()
  local out, seen = {}, {}
  local function add(id) if id and not seen[id] then seen[id] = true out[#out + 1] = id end end
  if C_Bank and C_Bank.FetchPurchasedBankTabIDs and Enum and Enum.BankType and Enum.BankType.Character then
    local ok, ids = pcall(C_Bank.FetchPurchasedBankTabIDs, Enum.BankType.Character)
    if ok then for _, id in ipairs(ids or {}) do add(id) end end
  end
  if #out == 0 then
    add(Enum and Enum.BagIndex and Enum.BagIndex.Bank or -1)
    local first = math.max(NUM_TOTAL_EQUIPPED_BAG_SLOTS or 0, NUM_BAG_SLOTS or 4) + 1
    for i = 0, (NUM_BANKBAGSLOTS or 0) - 1 do add(first + i) end
  end
  return out
end

local function FreeBagSlots()
  local n = 0
  for bag = 0, NUM_BAG_SLOTS or 4 do
    local free, family = C_Container.GetContainerNumFreeSlots(bag)
    if free and (family or 0) == 0 then n = n + free end
  end
  return n
end

-- wants: { { id, n } } -> takes stacks until each is covered
function CW.TakeFromBank(wants)
  CW.Commit("took its materials from the bank")
  if not S.ctx.bank or S.taking then return end
  local queue, names = {}, {}
  for _, w in ipairs(wants) do
    local got = 0
    for _, bag in ipairs(CW.BankIDs()) do
      for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
        if got >= w.n then break end
        local info = C_Container.GetContainerItemInfo(bag, slot)
        if info and info.itemID == w.id and not info.isLocked then
          queue[#queue + 1] = { bag = bag, slot = slot, id = w.id, n = info.stackCount or 1 }
          got = got + (info.stackCount or 1)
        end
      end
    end
    if got > 0 then names[#names + 1] = got .. " " .. CW.ItemName(w.id) end
  end
  if #queue == 0 then CW.Msg("Couldn't find them in the bank. Open its bags?", "bad") return end
  S.taking = { queue = queue, total = #queue, done = 0, text = table.concat(names, ", ") }
  CW.Log("bank take: %s", S.taking.text)
end

local function PumpTaking()
  local t = S.taking
  if not t then return end
  if not S.ctx.bank then S.taking = nil CW.Msg("The bank closed.", "bad") return end
  for _ = 1, 3 do
    local e = table.remove(t.queue, 1)
    if not e then
      S.taking = nil
      CW.Msg("Took " .. t.text .. " from the bank.", "good")
      return
    end
    if FreeBagSlots() == 0 then
      S.taking = nil
      CW.Msg("Your bags are full.", "bad")
      return
    end
    local info = C_Container.GetContainerItemInfo(e.bag, e.slot)
    if info and info.itemID == e.id then C_Container.UseContainerItem(e.bag, e.slot) end
    t.done = t.done + 1
  end
  CW.Changed()
end

---------------------------------------------------------------------------------------------------------------------
-- The mailbox: take out what the route needs (your auction house buys, recipe items, materials sent to you).

-- What the whole route uses, by item: its crafts' materials (and the raw materials of the ones you make), and one of
-- each recipe item it learns from.
function CW.RouteNeeds()
  local need = {}
  local function add(id, n) need[id] = (need[id] or 0) + n end
  for _, st in ipairs(S.plan and S.plan.steps or {}) do
    local r = K.Known.Recipe(st.spell)
    local n = math.ceil((st.crafts or 0) - 1e-9)
    for i = 1, #(r and r.reagents or {}), 2 do
      local id, qty = r.reagents[i], r.reagents[i + 1] * n
      add(id, qty)
      local mk = st.make and st.make[id]
      local ir = mk and K.Known.Recipe(mk.spell)
      if ir then
        local crafts = math.ceil(mk.per * n - 1e-9)
        for j = 1, #ir.reagents, 2 do add(ir.reagents[j], ir.reagents[j + 1] * crafts) end
      end
    end
    for _, l in ipairs(CW.StepLearns(st)) do
      local item = l.src and l.src.item
      if item then need[item] = math.max(need[item] or 0, 1) end
    end
  end
  return need
end

-- What the open mailbox holds that can be taken (no cash-on-delivery or GM mail): { [id] = count }.
function CW.MailItems()
  local out = {}
  if not (S.ctx.mail and GetInboxNumItems and GetInboxItem and GetInboxHeaderInfo) then return out end
  for i = 1, GetInboxNumItems() or 0 do
    local _, _, _, _, _, cod, _, items, _, _, _, _, isGM = GetInboxHeaderInfo(i)
    if (items or 0) > 0 and (cod or 0) == 0 and not isGM then
      for a = 1, ATTACHMENTS_MAX_RECEIVE or 16 do
        local _, id, _, count = GetInboxItem(i, a)
        if id then out[id] = (out[id] or 0) + (count or 1) end
      end
    end
  end
  return out
end

-- What to take from the open mailbox for the route: { { id, n } } (n: what the route still needs past your bags,
-- up to what's there), in route order of first use.
function CW.MailWants()
  local inMail = CW.MailItems()
  if not next(inMail) then return {} end
  local need, out = CW.RouteNeeds(), {}
  for id, n in pairs(need) do
    local short = n - CW.Count(id)
    if short > 0 and (inMail[id] or 0) > 0 then out[#out + 1] = { id = id, n = math.min(short, inMail[id]) } end
  end
  table.sort(out, function(a, b) return a.id < b.id end)
  return out
end

-- Takes them: Hammerprice Mail's opener when it's there (one request at a time, as Blizzard's Open All does), else a
-- simple one of our own.
function CW.TakeFromMail(wants)
  CW.Commit("took its materials from the mail")
  if not S.ctx.mail or S.mailTaking then return end
  local want, names = {}, {}
  for _, w in ipairs(wants) do
    want[w.id] = w.n
    names[#names + 1] = w.n .. " " .. CW.ItemName(w.id)
  end
  if not next(want) then return end
  local text = table.concat(names, ", ")
  S.mailTaking = { text = text, want = want, next = 0, at = GetTime(), took = 0, total = 0 }
  for _, n in pairs(want) do S.mailTaking.total = S.mailTaking.total + n end
  CW.Log("mail take: %s", text)
  CW.Changed()
end

local function MailTakeDone(reason)
  local t = S.mailTaking
  if not t then return end
  S.mailTaking = nil
  S.settleUntil = GetTime() + 2
  if reason == "full" then S.mailFull = true CW.Notify("Your bags are full. Make room, then take the rest.")
  elseif reason == "closed" then CW.Msg("The mailbox closed.", "bad")
  else CW.Msg("Took " .. t.text .. " from the mail.", "good") end
  CW.ReplanSoon(0.5)
  CW.Changed()
end
CW.MailTakeDone = MailTakeDone

-- At the mailbox with Craftwright open: take what the route needs without a click (setting). A few tries a visit, and
-- none once the bags are full.
function CW.AutoMail()
  if not (DB.autoMail and CW.ready and S.ctx.mail and S.plan and CW.UI.Shown()) then return end
  if S.mailTaking or S.mailFull or (S.mailTries or 0) >= 3 then return end
  local wants = CW.MailWants()
  if #wants == 0 then return end
  S.mailTries = (S.mailTries or 0) + 1
  CW.Log("mailbox: taking what the route needs on its own")
  CW.TakeFromMail(wants)
end

-- One attachment at a time, as Blizzard's Open All does: never while the client has a mail command pending, and the
-- next only once the mailbox shows the last one gone (or 3 seconds pass), so nothing is asked for twice.
local function PumpMail()
  local t = S.mailTaking
  if not t then return end
  if not S.ctx.mail then MailTakeDone("closed") return end
  if GetTime() < t.next then return end
  if C_Mail and C_Mail.IsCommandPending and C_Mail.IsCommandPending() then return end
  local last = t.last
  if last and GetTime() - last.at < 3 then
    local _, id, _, count = GetInboxItem(last.i, last.a)
    if GetInboxNumItems() == last.mails and id == last.id and count == last.count then return end
  end
  t.last = nil
  for i = 1, GetInboxNumItems() or 0 do
    local _, _, _, _, _, cod, _, items, _, _, _, _, isGM = GetInboxHeaderInfo(i)
    if (items or 0) > 0 and (cod or 0) == 0 and not isGM then
      for a = ATTACHMENTS_MAX_RECEIVE or 16, 1, -1 do
        local _, id, _, count = GetInboxItem(i, a)
        if id and (t.want[id] or 0) > 0 then
          if FreeBagSlots() == 0 then MailTakeDone("full") return end
          t.last = { i = i, a = a, id = id, count = count, mails = GetInboxNumItems(), at = GetTime() }
          TakeInboxItem(i, a)
          t.want[id] = t.want[id] - (count or 1)
          t.took = t.took + (count or 1)
          t.next = GetTime() + 0.15
          return
        end
      end
    end
  end
  MailTakeDone("done")
end

---------------------------------------------------------------------------------------------------------------------
-- Buying: from the vendor in front of you, or the auction house (commodities by quote and confirm; a recipe item by
-- its cheapest auction).

local function MerchantIndex(id)
  if not (S.ctx.merchant and GetMerchantNumItems and GetMerchantItemID) then return nil end
  for i = 1, GetMerchantNumItems() or 0 do
    if GetMerchantItemID(i) == id then
      local price, stack, purchasable, extended
      if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
        local info = C_MerchantFrame.GetItemInfo(i)
        if info then price, stack, purchasable, extended = info.price, info.stackCount, info.isPurchasable, info.hasExtendedCost end
      elseif GetMerchantItemInfo then
        local _, _, p, q, _, buyable, _, ext = GetMerchantItemInfo(i)
        price, stack, purchasable, extended = p, q, buyable, ext
      end
      if not extended and purchasable ~= false and (price or 0) > 0 then
        return i, price / math.max(1, stack or 1)
      end
    end
  end
end
CW.MerchantIndex = MerchantIndex

function CW.BuyFromMerchant(id, n)
  -- a second press before the first lands in the bags would buy it twice
  local last = S.vendorBuy
  if last and last.id == id and GetTime() - last.at < 2 and CW.Count(id) <= last.had then return end
  local i, each = MerchantIndex(id)
  if not i then CW.Msg("This vendor doesn't sell " .. CW.ItemName(id) .. ".", "bad") return end
  if GetMoney() < each * n then CW.Msg("Not enough gold for " .. n .. " " .. CW.ItemName(id) .. ".", "bad") return end
  S.vendorBuy = { id = id, at = GetTime(), had = CW.Count(id) }
  CW.Commit("bought its materials")
  local paid = CW.Paid()
  paid[id] = (paid[id] or 0) + n
  if S.prof then CW.PaidFor()[id] = S.prof.skill end
  local max = math.max(1, GetMerchantItemMaxStack and GetMerchantItemMaxStack(i) or n)
  local left = n
  while left > 0 do
    local take = math.min(left, max)
    BuyMerchantItem(i, take)
    left = left - take
  end
  CW.Log("vendor buy %d x %d (%s)", n, id, CW.Money(each * n))
  CW.Msg("Bought " .. n .. " " .. CW.ItemName(id) .. " for " .. CW.Money(each * n) .. ".", "good")
end

-- At the auction house: everything to buy here, the step's materials (with spare) and the next steps' (buyAhead),
-- as many as are listed of each: { { id, n, cost, spare, ahead } }.
function CW.ShoppingList(c)
  local out, seen = {}, {}
  for _, b in ipairs(c and c.buys or {}) do
    if b.kind ~= "vendor" and not seen[b.id] then
      seen[b.id] = true
      out[#out + 1] = { id = b.id, n = b.n, spare = b.spare }
    end
  end
  for _, b in ipairs(CW.LegBuys()) do
    if not seen[b.id] then
      seen[b.id] = true
      out[#out + 1] = { id = b.id, n = b.n, ahead = true }
    end
  end
  local keep = {}
  for _, b in ipairs(out) do
    local cost, listed = CW.BuyCost(b.id, b.n)
    if listed and listed < b.n then b.n, b.few = listed, true end
    b.cost = cost
    if b.n > 0 then keep[#keep + 1] = b end
  end
  return keep
end

-- One click each, the list in order (the game wants a click behind every purchase). When the price that comes back
-- is what was expected (no more than 15% over), it's paid without a second click.
function CW.BuyNext(b, count)
  if not (b and S.ctx.ah) or S.quote then return end
  S.shop = S.shop or { done = 0 }
  if count then S.shop.total = S.shop.done + count end
  CW.StartPurchase(b.id, b.n, b.cost)
  if S.quote then S.quote.shop = true end
end

local function ShopLabel()
  local sh = S.shop
  if not (sh and sh.total and sh.total > 1) then return nil end
  return "Buy all: " .. math.min(sh.done + 1, sh.total) .. " of " .. sh.total
end

function CW.StartPurchase(id, n, expect)
  if not S.ctx.ah or S.quote then return end
  S.quote = { id = id, n = n, expect = expect, at = GetTime() }
  CW.Log("quote %d x %d (expect %s)", n, id, tostring(expect))
  MW().AH.StartCommodityPurchase(id, n)
end

function CW.ConfirmPurchase()
  local q = S.quote
  if not (q and q.total) or q.confirmed or GetTime() < (q.readyAt or 0) then return end
  if GetMoney() < q.total then
    MW().AH.CancelCommodityPurchase()
    S.quote = nil
    CW.Msg("Not enough gold for that.", "bad")
    return
  end
  q.confirmed, q.at = true, GetTime()
  CW.Log("confirm %d x %d for %s", q.n, q.id, CW.Money(q.total))
  MW().AH.ConfirmCommodityPurchase(q.id, q.n)
end

function CW.CancelPurchase(why)
  if S.quote and not S.quote.confirmed and MW() then pcall(MW().AH.CancelCommodityPurchase) end
  S.quote = nil
  if why then CW.Msg(why, "bad") end
end

-- A recipe item on the auction house: the first press looks for it, the second buys the cheapest.
function CW.FindRecipe(id)
  if not S.ctx.ah or S.offer then return end
  S.offer = { id = id, at = GetTime() }
  MW().AH.Search(id)
end

function CW.BuyOffer()
  local o = S.offer
  if not (o and o.l) or o.confirmed then return end
  if GetMoney() < o.l.buyout then S.offer = nil CW.Msg("Not enough gold for that.", "bad") return end
  o.confirmed, o.at = true, GetTime()
  MW().AH.BuyAuction(o.l.auctionID, o.l.buyout)
end

---------------------------------------------------------------------------------------------------------------------
-- Vendor flips: auctions listed for less than a vendor pays for them. Bought, then sold to any vendor, each makes the
-- difference: buying costs no fee and a vendor takes none. Found in Marketwright's data: each item whose newest look
-- (your full scan, a guildmate's, a search) has its lowest under the vendor price, with how many are under it from
-- your latest full scan's listings, or a search of ours since. At the auction house a click on one checks it's still
-- there, and the next buys it, never for more than a vendor pays.

local FLIP_ROWS = 30    -- the most kept, the best first
local FLIP_FRESH = 60   -- seconds: a check this recent is what a click buys

local function FlipMarket()
  local mw = MW()
  if not (mw and mw.Item and mw.I and mw.I.Market) then return nil end
  local ok, m = pcall(mw.I.Market)
  if not (ok and m) then return nil end
  return mw, m
end

-- What the list is worked out from: a new full scan (yours or a guildmate's) or another setting works it out again.
function CW.FlipKey()
  local _, m = FlipMarket()
  if not m then return nil end
  return (m.prev and m.prev.t or 0) .. "/" .. (m.scanAt or 0) .. "/" .. tostring(DB.flipMin) .. "/" .. tostring(DB.flipMinGear)
end

-- Listings { price (each), qty, own } under the vendor price: units, cost.
-- floor: for gear (one a click), only those that each make at least this much.
local function UnderVendor(list, sell, floor)
  local n, cost = 0, 0
  for _, l in ipairs(list or {}) do
    if not l.own and (l.price or 0) > 0 and l.price < sell and (not floor or sell - l.price >= floor) then
      n, cost = n + l.qty, cost + l.price * l.qty
    end
  end
  return n, cost
end

-- What a flip must make, or nil when that kind is off. Something that stacks: the whole buy, one click (DB.flipMin).
-- Gear: each one, a click each (DB.flipMinGear), so 141 shoulders at 8c apiece aren't worth it however they add up.
function CW.FlipFloor(single)
  local v
  if single then v = DB.flipMinGear else v = DB.flipMin end
  return v and math.max(1, v) or nil
end
function CW.FlipsOn() return (DB.flipMin or DB.flipMinGear) and true or false end

-- Typed money: "2s", "50c", "1g 5s 3c" -> copper; "off", "0" or nothing -> false; anything else -> nil.
function CW.ParseMoney(text)
  local t = (text or ""):lower():gsub(",", ""):gsub("^%s+", ""):gsub("%s+$", "")
  if t == "" or t == "off" or t == "0" then return false end
  local total, rest = 0, t
  for n, u in t:gmatch("(%d+)%s*([gsc])") do total = total + tonumber(n) * (u == "g" and 10000 or u == "s" and 100 or 1) end
  rest = rest:gsub("%d+%s*[gsc]", ""):gsub("%s", "")
  if rest ~= "" or not t:find("%d") then return nil end
  return total > 0 and total or false
end

-- The minimums in words: "stacks 1s, gear 10s each".
function CW.FlipFloorText()
  local s, g = CW.FlipFloor(false), CW.FlipFloor(true)
  return "stacks " .. (s and CW.Money(s) or "off") .. ", gear " .. (g and (CW.Money(g) .. " each") or "off")
end

-- Works the list out, a little a frame, then calls done(list):
-- { key, at, rows, count (rows before the cut to FLIP_ROWS), total (their profit), unknown (items whose vendor price
--   the client doesn't know yet), asked, scanAt (your full scan's time), off, missing }
-- A row: { kind = "flip", id, sell (a vendor pays each), low (lowest each), n, cost, profit, t (when n and cost were
-- seen), src ("scan", "search", "live", or "low": only the lowest is known, n is nil and profit is one's) }.
-- A row you've checked or bought from keeps its state while its item stays on the list (a bought one until a newer
-- full scan).
function CW.FindFlips(done)
  local mw, m = FlipMarket()
  if not m then
    S.flips = { rows = {}, count = 0, total = 0, unknown = 0, asked = 0, missing = true }
    if done then done(S.flips) end
    return
  end
  local key = CW.FlipKey()
  if S.flips and S.flips.key == key then if done then done(S.flips) end return end
  if S.flipJob then
    if done then S.flipJob.done[#S.flipJob.done + 1] = done end
    return
  end
  local job = { key = key, done = { done } }
  S.flipJob = job
  local old = {}
  -- rows you've checked or bought from, as they are; a bought one only until a scan newer than buying it
  for _, r in ipairs(S.flips and S.flips.rows or {}) do
    if r.live or (r.got and not r.done) or (r.done and (m.scanAt or 0) <= (r.doneAt or 0)) then old[r.id] = r end
  end
  local out = { key = key, rows = {}, count = 0, total = 0, unknown = 0, asked = 0, scanAt = m.prev and m.prev.t }
  local gearFloor = CW.FlipFloor(true)
  local function body(yield)
    if not CW.FlipsOn() then out.off = true return end
    local cand, seen, k = {}, {}, 0
    local function consider(id)
      if seen[id] then return end
      seen[id] = true
      k = k + 1
      if k % 400 == 0 then yield() end
      local low, listed, _, at = mw.Item(id)
      if not (low and (listed or 0) > 0) then return end
      local sell = CW.SellPrice(id)
      if not sell then
        out.unknown = out.unknown + 1
        out.asked = out.asked + 1
        CW.WantSellPrice(id, CW.FlipPricesIn)
      elseif sell > 0 and low < sell then
        local stack = CW.StackSize(id)
        if not stack then
          -- not loaded: one to a slot or a stack isn't known, so it waits for the game rather than being guessed
          out.unknown = out.unknown + 1
          out.asked = out.asked + 1
          CW.WantSellPrice(id, CW.FlipPricesIn)
        elseif CW.FlipFloor(stack == 1) then
          cand[id] = { sell = sell, low = low, at = at, single = stack == 1 }
        end
      end
    end
    local okI, items = pcall(mw.I.Items)
    for id in pairs(okI and items or {}) do consider(id) end
    for id in pairs(m.searched or {}) do consider(id) end
    -- how many are under the vendor price: each listing of your latest full scan. Also each item's biggest listing,
    -- for the watch list's best case (CW.FlipReach).
    local prev, lots, big = m.prev, {}, {}
    local csv = prev and prev.data and mw.I.Unpack and mw.I.Unpack(prev.enc, prev.data)
    if csv then
      local j = 0
      for sid, sc, sb in csv:gmatch("\n(%d+),(%d+),(%d+)") do
        j = j + 1
        if j % 20000 == 0 then yield() end
        local id, c = tonumber(sid), tonumber(sc)
        if c > (big[id] or 0) then big[id] = c end
        local e = cand[id]
        if e then
          local b = tonumber(sb)
          if b < e.sell * c and (not e.single or e.sell * c - b >= gearFloor) then
            local l = lots[e]
            if not l then l = { n = 0, cost = 0 } lots[e] = l end
            l.n, l.cost = l.n + c, l.cost + b
          end
        end
      end
    end
    if csv then
      local under = {}
      for id, e in pairs(cand) do
        local l = lots[e]
        if l then under[id] = e.sell * l.n - l.cost end
      end
      S.reach = { t = prev.t, big = big, under = under }
    end
    if not next(cand) then return end
    local now = CW.Now()
    for id, e in pairs(cand) do
      local row = old[id]
      if not row then
        row = { kind = "flip", id = id, sell = e.sell, low = e.low, t = e.at, src = "low" }
        local b = S.books[id]
        if b and now - b.t < BOOK_FRESH and b.t >= (prev and prev.t or 0) then
          row.n, row.cost = UnderVendor(b.list, e.sell, e.single and gearFloor)
          row.t, row.src = b.t, "search"
        elseif lots[e] then
          row.n, row.cost = lots[e].n, lots[e].cost
          row.t, row.src = prev.t, "scan"
        end
        row.profit = row.n and (e.sell * row.n - row.cost) or (e.sell - e.low)
      end
      if row.done or row.gone or row.live or ((not row.n or row.n > 0) and row.profit >= CW.FlipFloor(e.single)) then
        out.rows[#out.rows + 1] = row
        if not (row.done or row.gone) then out.total = out.total + (row.profit or 0) end
      end
    end
    table.sort(out.rows, function(a, b)
      if a.profit ~= b.profit then return (a.profit or 0) > (b.profit or 0) end
      return a.id < b.id
    end)
    out.count = #out.rows
    for i = #out.rows, FLIP_ROWS + 1, -1 do out.rows[i] = nil end
    for i, r in ipairs(out.rows) do r.ord = i end
  end
  local function finish(ok, err)
    if S.flipJob == job then S.flipJob = nil end
    if not ok then CW.Log("vendor flips: %s", tostring(err)) end
    out.at = CW.Now()
    S.flips = out
    CW.Log("vendor flips: %d (+%s), %d vendor prices not known yet", out.count, CW.Money(out.total), out.unknown)
    for _, fn in ipairs(job.done) do pcall(fn, out) end
    CW.Changed()
  end
  if mw.I.Run then
    mw.I.Run("flips", body, finish)
  else
    local ok, err = pcall(body, function() end)
    finish(ok, err)
  end
end

-- Vendor prices came in: the list is worked out again (no more than every 10 seconds).
function CW.FlipPricesIn()
  local fl = S.flips
  if not fl then return end
  local wait = 10 - (CW.Now() - (fl.at or 0))
  C_Timer.After(math.max(0, wait), function() if S.flips == fl then fl.key = nil CW.Changed() end end)
end

-- Watching likely flips between full scans: stackables whose lowest is under what a vendor pays, or close to it, are
-- searched one at a time at the auction house while nothing else is (one every few seconds), so the list stays current
-- without waiting for the next full scan. Only with the window open, at the auction house, with flips on.
local WATCH_EVERY, WATCH_MAX, WATCH_NEAR, WATCH_LIST = 0.5, 300, 1.15, 60
local BG_GAP = 0.5   -- seconds between searches nobody clicked for (the flip watch's and the money list's together)
CW.SWEEP_EVERY = 10  -- seconds between sweeps of the whole auction house's list (Marketwright's AH.Sweep)
CW.HOT_KEEP = 30     -- seconds a sweep's find waits to be checked before it's dropped
-- The most a search of a stackable could plausibly show, by your last full scan: what was under the vendor price then,
-- or its biggest listing at 15% under today's lowest, whichever is more. nil when the scan didn't have it.
function CW.FlipReach(id, sell, low)
  local r = S.reach
  local big = r and r.big[id]
  if not big then return nil end
  return math.max(r.under[id] or 0, (sell - low / WATCH_NEAR) * big)
end

-- Watched: stackables whose lowest is under what a vendor pays or near it (a search shows every listing, so how many
-- are under), and gear under it by at least a click's worth. A stackable whose best case can't make your minimum
-- isn't watched, until a newer full scan says it could. A sweep finds the rest between.
-- Only cloth and what was under a vendor's price in the last day: the sweep sees every item's lowest about once a
-- minute, so a long watch list (223, about 4 minutes round at best) found nothing the sweep didn't. The sweeps take
-- most of the house's turns (45 s of every 55 on 5 Dec), and the watch has the gaps. The owner chose this, 5 Dec 2026.
CW.WATCH_RECENT = 24 * 3600

-- An item seen under a vendor's price (a sweep's find, or a check): watched for a day.
function CW.FlipSeen(id)
  if not (DB and id) then return end
  DB.flipSeen = DB.flipSeen or {}
  DB.flipSeen[id] = CW.Now()
end

function CW.FlipWatchList()
  local mw = MW()
  if not (mw and mw.I and mw.I.Items and mw.Item) then return {} end
  local ok, items = pcall(mw.I.Items)
  local cand = {}
  local seen, now = DB.flipSeen or {}, CW.Now()
  for id, t in pairs(seen) do if now - t > CW.WATCH_RECENT then seen[id] = nil end end
  for id in pairs(ok and items or {}) do
    local low, listed = mw.Item(id)
    local sell = DB.sellPrices and DB.sellPrices[id]
    local single = (CW.StackSize(id) or 1) == 1
    local floor = CW.FlipFloor(single)
    if low and (listed or 0) > 0 and sell and sell > 0 and floor
       and ((not single and low < sell * WATCH_NEAR and (CW.FlipReach(id, sell, low) or floor) >= floor)
            or (single and sell - low >= floor)) then
      if seen[id] or CW.IsCloth(id) then cand[#cand + 1] = { id = id, r = low / sell } end
    end
  end
  table.sort(cand, function(a, b) if a.r ~= b.r then return a.r < b.r end return a.id < b.id end)
  local out = {}
  for i = 1, math.min(WATCH_MAX, #cand) do out[i] = cand[i].id end
  return out
end

-- Cloth (item class 7, Trade Goods; subclass 5, Cloth: GetItemInfoInstant's 6th and 7th answers, warcraft.wiki.gg
-- ItemType) is watched more often: every other search from the watch list is the next cloth. The owner, 5 Dec 2026:
-- "i think cloth needs a more frequent check than the rest to try and jump on it".
function CW.IsCloth(id)
  local instant = C_Item and C_Item.GetItemInfoInstant or rawget(_G, "GetItemInfoInstant")
  if not instant then return false end
  local ok, _, _, _, _, _, class, sub = pcall(instant, id)
  return ok and class == 7 and sub == 5 or false
end

function CW.PumpFlipWatch()
  -- at the auction house with flips on: the list there is open (or the main window is)
  if not (S.ctx.ah and DB and CW.FlipsOn() and (CW.UI.Shown() or (CW.UI.ShopShown and CW.UI.ShopShown()))) then S.watch = nil return end
  local w = S.watch
  if not w or GetTime() - w.built > WATCH_LIST then
    -- worked out again each minute, carrying on from where it was: from the top each time, a long list's end was never
    -- reached (224 watched, about one search a second)
    w = { list = CW.FlipWatchList(), i = w and w.i or 0, built = GetTime(), next = (w and w.next) or 0, seen = w and w.seen or 0,
          fast = {}, isFast = {}, fi = w and w.fi or 0 }
    for _, id in ipairs(w.list) do if CW.IsCloth(id) then w.fast[#w.fast + 1], w.isFast[id] = id, true end end
    S.watch = w
  end
  if w.cur and GetTime() - w.cur.at > 8 then w.cur = nil end
  CW.FlipSweep()
  if w.cur or GetTime() < w.next then return end
  local hot = CW.FlipHotNext()
  local rowNext = not hot and CW.FlipRowNext()
  if not hot and not rowNext and #w.list == 0 then return end
  -- anything you clicked, or the price check, goes first; the money list's watch takes turns with this one
  if S.refresh or S.quote or S.offer or S.checking or S.flipBuy or S.listing or S.selling then return end
  if (S.mwatch and S.mwatch.cur) or GetTime() < (S.bgNext or 0) or CW.BgWait() then return end
  if not AHReady() then return end
  local id = hot or rowNext
  if hot then S.flipHot[hot] = nil
  elseif rowNext then
    S.flipAuto = S.flipAuto or {}
    S.flipAuto[rowNext] = GetTime()
  else
    -- round the watch list, past what's ready on the flip list already (checked just now); every other one cloth
    local ready = {}
    for _, r in ipairs(S.flips and S.flips.rows or {}) do if CW.FlipIsReady(r) then ready[r.id] = true end end
    w.alt = not w.alt
    local list, at = w.list, "i"
    if w.alt and #w.fast > 0 then list, at = w.fast, "fi" end
    for _ = 1, #list do
      w[at] = w[at] % #list + 1
      id = list[w[at]]
      -- cloth has its own turns: not again in the others'
      if not (ready[id] or (at == "i" and w.isFast[id] and #w.fast < #w.list)) then break end
    end
  end
  w.cur, w.next = { id = id, at = GetTime(), hot = hot and true or nil }, GetTime() + WATCH_EVERY
  S.bgNext = GetTime() + BG_GAP
  MW().AH.Search(id)
end

-- The money list, open at the auction house, keeps its rows on screen fresh: the auction house tells nobody when
-- something sells or goes up, so they're searched again, one every few seconds when nothing else is waiting, the
-- longest unchecked first (each crafted thing after 2 minutes, its materials after 5).
local MWATCH_EVERY, MWATCH_ITEM, MWATCH_MAT = 3, 120, 300
function CW.MoneyWatchPick()
  local mw = MW()
  if not (mw and mw.Item) then return nil end
  local w = S.mwatch or { tried = {} }
  local now, gt = CW.Now(), GetTime()
  local best, bestAge
  local function consider(id, old)
    if not id or CW.Vendor(id) then return end
    if w.tried[id] and gt - w.tried[id] < old then return end
    local _, _, _, t = mw.Item(id)
    local age = t and (now - t) or math.huge
    if age >= old and (not best or age > bestAge) then best, bestAge = id, age end
  end
  local rows = CW.UI.MoneyOnScreen and CW.UI.MoneyOnScreen() or {}
  for _, r in ipairs(rows) do consider(r.item, MWATCH_ITEM) end
  if best then return best end
  for _, r in ipairs(rows) do
    for _, m in ipairs(r.mats or {}) do consider(m.id, MWATCH_MAT) end
  end
  return best
end

function CW.PumpMoneyWatch()
  local mw = MW()
  if not (S.ctx.ah and mw and mw.AH and CW.UI.MoneyShown and CW.UI.MoneyShown()) then S.mwatch = nil return end
  local w = S.mwatch
  if not w then w = { tried = {}, next = 0 } S.mwatch = w end
  if w.cur and GetTime() - w.cur.at > 8 then w.cur = nil end
  if w.cur or GetTime() < w.next or GetTime() < (S.bgNext or 0) or CW.BgWait() then return end
  if S.refresh or S.quote or S.offer or S.checking or S.flipBuy or S.listing or S.selling then return end
  if S.watch and S.watch.cur then return end
  if not AHReady() then return end
  local id = CW.MoneyWatchPick()
  if not id then return end
  w.cur, w.next, w.tried[id] = { id = id, at = GetTime() }, GetTime() + MWATCH_EVERY, GetTime()
  S.bgNext = GetTime() + BG_GAP
  mw.AH.Search(id)
end

function CW.MoneyWatched(id)
  local w = S.mwatch
  if w and w.cur and w.cur.id == id then w.cur, w.seen, w.lastGT, w.lastId = nil, (w.seen or 0) + 1, GetTime(), id end
end

-- A watched item's search came back: the list is worked out again (no more than every 15 seconds) when it's on it or
-- now under what a vendor pays.
function CW.FlipWatched(id, ls, kind)
  local w = S.watch
  if not (w and w.cur and w.cur.id == id) then return end
  w.cur, w.seen, w.lastAt, w.lastGT, w.lastId = nil, w.seen + 1, CW.Now(), GetTime(), id
  local sell = CW.SellPrice(id) or 0
  local under = false
  for _, l in ipairs(ls or {}) do if not l.own and (l.price or 0) > 0 and l.price < sell then under = true break end end
  local onList
  for _, r in ipairs(S.flips and S.flips.rows or {}) do if r.id == id then onList = r end end
  if not (under or onList) then return end
  -- what the search found is what a click buys now: ready, on top of the list
  if kind and S.flips and not S.flipBuy and not S.quote then pcall(CW.FlipFound, id, ls, kind, onList) end
  local fl = S.flips
  if not fl or fl.rebuildAt then return end
  fl.rebuildAt = true
  C_Timer.After(math.max(0, 15 - (CW.Now() - (fl.at or 0))), function()
    if S.flips == fl then fl.key = nil CW.Changed() end
  end)
end

-- The next row on the flip list to check by itself, so a press buys rather than checks: the top one not ready, not
-- done or gone, and not checked this way in the last FLIP_FRESH (a ready one that goes stale is checked again). When
-- is kept by item (S.flipAuto), not on the row: the list is worked out again with new rows.
-- Ahead of the watch list, after the sweep's finds. On 5 Dec the owner pressed "Check Runecloth": "that is what i'm
-- trying to skip".
function CW.FlipRowNext()
  local now = GetTime()
  for _, r in ipairs(S.flips and S.flips.rows or {}) do
    local at = S.flipAuto and S.flipAuto[r.id]
    if not (r.done or r.gone or CW.FlipIsReady(r)) and (not at or now - at >= FLIP_FRESH) then return r.id end
  end
  return nil
end

-- A row checked within FLIP_FRESH: a click (or the key) buys it.
function CW.FlipIsReady(r) return r and r.live and GetTime() - r.live.at < FLIP_FRESH and not (r.done or r.gone) or false end

-- The ready one that makes most, for the key (nil: none).
function CW.FlipBestReady()
  local best
  for _, r in ipairs(S.flips and S.flips.rows or {}) do
    if CW.FlipIsReady(r) and (not best or (r.profit or 0) > (best.profit or 0)) then best = r end
  end
  return best
end

-- The rows to show at the auction house (worked out again when the data's moved on), or none with flips off. The ones
-- ready to buy first; the rest keep their places (the most profit first, as worked out; one bought keeps its place).
function CW.FlipRows()
  if not (S.ctx.ah and CW.FlipsOn()) then return {} end
  local key = CW.FlipKey()
  if key and not S.flipJob and not (S.flips and S.flips.key == key) then CW.FindFlips() end
  local rows = S.flips and S.flips.rows or {}
  for i, r in ipairs(rows) do if not r.ord then r.ord = i end end
  table.sort(rows, function(a, b)
    local ra, rb = CW.FlipIsReady(a), CW.FlipIsReady(b)
    if ra ~= rb then return ra end
    if a.ord ~= b.ord then return a.ord < b.ord end
    if (a.profit or 0) ~= (b.profit or 0) then return (a.profit or 0) > (b.profit or 0) end
    return a.id < b.id
  end)
  return rows
end

-- You're listing something (the auction house's Sell tab): our searches and sweeps wait, so the house takes your post
-- ("You're doing that too fast" when it can't). Also after the game said that, for a few seconds (S.bgQuiet).
function CW.Selling()
  local f = rawget(_G, "AuctionHouseFrame")
  if type(f) ~= "table" then return false end
  for _, k in ipairs({ "CommoditiesSellFrame", "ItemSellFrame" }) do
    local s = rawget(f, k)
    if type(s) == "table" and s.IsVisible and s:IsVisible() then return true end
  end
  return false
end
function CW.BgWait() return CW.Selling() or GetTime() < (S.bgQuiet or 0) end

-- Sweeps: the whole auction house's list, every CW.SWEEP_EVERY seconds while you're there with flips on. Anything in
-- it listed under what a vendor pays (by a click's worth) is searched next, ahead of the watch list.
function CW.FlipSweep()
  local mw = MW()
  local A = mw and mw.AH
  if not (A and A.Sweep and S.ctx.ah and CW.FlipsOn()) then return end
  if not S.flipLooker and mw.OnLook then
    S.flipLooker = true
    mw.OnLook(function(ids, kind) if kind == "browse" then pcall(CW.FlipLooked, ids) end end, "flips")
  end
  if CW.BgWait() or S.flipWant then
    if A.Sweeping() and A.SweepEnd then A.SweepEnd(false) end   -- its next pages would take your post's (or check's) turn
    return
  end
  if A.Sweeping() then return end
  local last = A.LastSweep()
  if (last and GetTime() - last < CW.SWEEP_EVERY) or (S.sweepTried and GetTime() - S.sweepTried < CW.SWEEP_EVERY) then return end
  if S.checking or S.quote or S.offer or S.flipBuy or S.listing or S.selling then return end
  S.sweepTried = GetTime()
  A.Sweep()
end

-- The auction house's list (a sweep, or you browsing): what's under a vendor's price goes to be searched.
function CW.FlipLooked(ids)
  if not (S.ctx.ah and DB and CW.FlipsOn()) then return end
  S.flipHot = S.flipHot or {}
  local now = GetTime()
  for id, e in pairs(ids or {}) do
    if e.b and (e.q or 0) > 0 then
      local sell = CW.SellPrice(id)
      if not sell then CW.WantSellPrice(id)
      elseif sell > e.b then
        local single = (CW.StackSize(id) or 1) == 1
        local gain = single and (sell - e.b) or (sell - e.b) * e.q
        local floor = CW.FlipFloor(single)
        if floor and gain >= floor and not S.flipHot[id] then
          local ready
          for _, r in ipairs(S.flips and S.flips.rows or {}) do if r.id == id and CW.FlipIsReady(r) then ready = true end end
          if not ready then S.flipHot[id] = now end
          CW.FlipSeen(id)
        end
      end
    end
  end
end

-- The sweep's find waiting longest (none older than CW.HOT_KEEP).
function CW.FlipHotNext()
  local best, at
  for id, t in pairs(S.flipHot or {}) do
    if GetTime() - t > CW.HOT_KEEP then S.flipHot[id] = nil
    elseif not at or t < at then best, at = id, t end
  end
  return best
end

-- A search of ours found an item under what a vendor pays: it's checked, so it goes on top of the list, ready to buy,
-- with a sound when it's new. row: its row already on the list, if it is.
function CW.FlipFound(id, ls, kind, row)
  local fl = S.flips
  local sell = CW.SellPrice(id) or 0
  if not fl or sell <= 0 then return end
  local onList = row ~= nil
  if not row then
    local low
    for _, l in ipairs(ls or {}) do if not l.own and (l.price or 0) > 0 and (not low or l.price < low) then low = l.price end end
    row = { kind = "flip", id = id, sell = sell, low = low, t = CW.Now(), src = "live" }
  end
  local was, before = CW.FlipIsReady(row), S.flipReady
  CW.FlipLive(row, kind, ls, false, true)
  if not onList then
    local floor = CW.FlipFloor(kind ~= "commodity")
    if not (row.live and floor) or (row.profit or 0) < floor then S.flipReady = before return end
    row.ord = 0
    table.insert(fl.rows, 1, row)
    fl.count, fl.total = (fl.count or 0) + 1, (fl.total or 0) + row.profit
  end
  if row.live and not was then
    CW.Log("flip ready: %d x %d, +%s", row.n or 0, id, CW.Money(row.profit or 0))
    CW.FlipPing(row)
  end
  CW.Changed()
end

-- The flip sounds to choose from in settings: the game's own, by the ids in its SOUNDKIT table (Blizzard's UI source,
-- the forever branch, SoundKitConstants.lua). The first is the default; map ping was the only one before 0.8.18.
CW.FLIP_SOUNDS = {
  { 12889, "Alarm clock" },     -- ALARM_CLOCK_WARNING_3
  { 8960, "Ready check" },      -- READY_CHECK
  { 18019, "Friend online" },   -- UI_BNET_TOAST
  { 31578, "Epic loot" },       -- UI_EPICLOOT_TOAST
  { 120, "Coins" },             -- LOOT_WINDOW_COIN_SOUND
  { 3175, "Map ping" },         -- MAP_PING
}
local PING = 3175

-- The chosen flip sound: its id and name, or nil when it's off.
function CW.FlipSound()
  if DB.flipSound == false then return nil end
  for _, s in ipairs(CW.FLIP_SOUNDS) do
    if s[1] == DB.flipSoundKit then return s[1], s[2] end
  end
  return CW.FLIP_SOUNDS[1][1], CW.FLIP_SOUNDS[1][2]
end

-- Settings: the next sound in the list (after the last, off; after off, the first), played so it's heard.
function CW.NextFlipSound(back)
  local list, at = CW.FLIP_SOUNDS, #CW.FLIP_SOUNDS + 1   -- the place after the last is off
  local cur = CW.FlipSound()
  for i, s in ipairs(list) do if s[1] == cur then at = i end end
  at = (at - 1 + (back and -1 or 1)) % (#list + 1) + 1
  if at > #list then DB.flipSound = false
  else DB.flipSound, DB.flipSoundKit = nil, list[at][1] CW.PlayFlipSound(list[at][1]) end
  CW.Changed()
end

-- On the Master channel, so it's heard with the game's sound effects turned down. A sound the game won't play falls
-- back to the map ping.
function CW.PlayFlipSound(kit)
  if not PlaySound then return end
  local ok, will = pcall(PlaySound, kit, "Master")
  if kit ~= PING and (not ok or will == false) then pcall(PlaySound, PING, "Master") end
end

-- The flip sound, not twice in a second.
-- row: the flip it's for. Heard once per flip: not again when the button relights after the house was busy, nor when
-- a check a minute later finds the same ones. Again only when more are listed under the vendor price than were heard.
-- The owner, 5 Dec 2026: "i am hearing a notification ... nothing changed".
function CW.FlipPing(row)
  local kit = CW.FlipSound()
  if not kit or not PlaySound then return end
  if row and row.id then
    S.flipHeard = S.flipHeard or {}
    local h = S.flipHeard[row.id]
    if h and (row.n or 0) <= h then return end
    S.flipHeard[row.id] = row.n or 0
  end
  if GetTime() - (S.flipSoundAt or -10) < 1 then return end
  S.flipSoundAt = GetTime()
  CW.PlayFlipSound(kit)
end

-- A check of one flip came back: what's under the vendor price now, and what a click buys. Your own listings don't
-- count. An item auction is bought whole (or one of a group of a non-stacking item), the one that makes most first.
function CW.FlipLive(row, kind, ls, go, quiet)
  local sell = CW.SellPrice(row.id) or row.sell
  row.sell = sell
  local live = { at = GetTime(), kind = kind, n = 0, cost = 0, auctions = {}, ladder = {} }
  local floor, small = CW.FlipFloor(true) or math.huge, 0   -- gear: each auction a click
  for _, l in ipairs(ls or {}) do
    if not l.own and (l.price or 0) > 0 and l.price < sell then
      if kind == "commodity" then
        live.n, live.cost = live.n + l.qty, live.cost + l.price * l.qty
        live.ladder[#live.ladder + 1] = { price = l.price, qty = l.qty }
      elseif l.auctionID then
        local a = l.each and { auctionID = l.auctionID, pay = l.price, units = 1, left = l.qty }
          or { auctionID = l.auctionID, pay = l.buyout or l.price * l.qty, units = l.qty, left = 1 }
        if a.pay < sell * a.units and sell * a.units - a.pay < floor then
          small = small + a.left   -- under the vendor price, but not worth a click
        elseif a.pay < sell * a.units then
          live.auctions[#live.auctions + 1] = a
          live.n, live.cost = live.n + a.units * a.left, live.cost + a.pay * a.left
        end
      end
    end
  end
  -- a stack is one buy: all of it under the vendor price must make the stack minimum, or none is worth the click.
  -- It used to take whatever was under: on 6 Dec a row the sweep had seen at +1s 6c was checked at +22c and bought.
  local sfloor = kind == "commodity" and CW.FlipFloor(false)
  if sfloor and live.n > 0 and sell * live.n - live.cost < sfloor then
    small, floor = live.n, sfloor
    live.n, live.cost, live.ladder = 0, 0, {}
  end
  table.sort(live.auctions, function(a, b) return sell * a.units - a.pay > sell * b.units - b.pay end)
  table.sort(live.ladder, function(a, b) return a.price < b.price end)
  row.n, row.cost, row.profit, row.t, row.src = live.n, live.cost, sell * live.n - live.cost, CW.Now(), "live"
  row.noDirect = nil   -- checked: a straight buy may go again once this goes stale
  -- fewer under the price than were heard (bought, or someone else got them): more again is news
  local heard = S.flipHeard and S.flipHeard[row.id]
  if heard and live.n < heard then S.flipHeard[row.id] = live.n > 0 and live.n or nil end
  if live.n == 0 then
    row.gone, row.live = true, nil
    if S.flipReady == row then S.flipReady = nil end
    if quiet then CW.Changed() return end
    CW.Msg(small > 0 and floor < math.huge and ("None worth " .. CW.Money(floor) .. " a click now: " .. CW.ItemName(row.id))
      or ("None under the vendor price now: " .. CW.ItemName(row.id)), "bad")
  else
    row.live = live
    CW.FlipSeen(row.id)
    -- the one that makes most is what a click (or the key) buys
    local fr = S.flipReady
    if not (quiet and fr and fr ~= row and fr.live and GetTime() - fr.live.at < FLIP_FRESH and (fr.profit or 0) >= row.profit) then
      S.flipReady = row
    end
    -- a stackable checked by a click: its price is asked for straight away (paid by itself when the game allows)
    if go and kind == "commodity" and not DB.startByClick then CW.FlipDo(row) end
  end
  CW.Changed()
end

-- What a click on a flip buys now: units, what it costs, what a vendor pays for them, the auction (gear), and whether
-- that's only part, as much as your gold pays for (the cheapest first; for gear, the auction that makes most of
-- those you can pay for). 0 units: not enough gold for one. nil: it needs a check first.
function CW.FlipOffer(row)
  local live = row and row.live
  if not (live and GetTime() - live.at < FLIP_FRESH) or row.done or row.gone then return nil end
  local money = GetMoney and GetMoney() or math.huge
  if live.kind == "commodity" then
    if live.cost <= money then return live.n, live.cost, row.sell * live.n, nil, false end
    local n, cost = 0, 0
    for _, l in ipairs(live.ladder or {}) do
      local take = math.min(l.qty, math.floor((money - cost) / l.price))
      if take > 0 then n, cost = n + take, cost + take * l.price end
      if take < l.qty then break end
    end
    return n, cost, row.sell * n, nil, true
  end
  if not live.auctions[1] then return nil end
  local any
  for i, a in ipairs(live.auctions) do
    if a.left - (a.bids or 0) > 0 then
      any = true
      if a.pay <= money then return a.units, a.pay, row.sell * a.units, a, i > 1 end
    end
  end
  if not any then return nil end
  return 0, 0, 0, nil, true
end

-- A stack on the list that isn't checked lately can go straight to the game's price for what was last seen under the
-- vendor price: the quote is the check (COMMODITY_PRICE_UPDATED buys only if a vendor still pays your minimum more
-- than it costs). n, cost, worth; nil when it can't: not a stack the auction house sells as one, no count seen, not
-- worth the minimum, not enough gold, or a straight buy of it was turned down since (then a check). The owner, 5 Dec
-- 2026: "why do i have to check then buy".
function CW.FlipDirect(row)
  if not row or row.noDirect or row.done or row.gone or not (row.n and row.n > 0 and row.cost) then return nil end
  local b = S.books[row.id]
  local commodity = b and b.commodity
  if commodity == nil and C_AuctionHouse and C_AuctionHouse.GetItemKeyInfo and C_AuctionHouse.MakeItemKey then
    local ok, info = pcall(function() return C_AuctionHouse.GetItemKeyInfo(C_AuctionHouse.MakeItemKey(row.id)) end)
    if ok and info then commodity = info.isCommodity end
  end
  if not commodity then return nil end
  local worth = (CW.SellPrice(row.id) or row.sell or 0) * row.n
  local floor = CW.FlipFloor(false)
  if not floor or worth - row.cost < floor or GetMoney() < row.cost then return nil end
  return row.n, row.cost, worth
end

-- A click on a flip: a check first (is it still there, at what), then buying what the check found. A stack not
-- checked lately goes straight to the price instead (CW.FlipDirect).
function CW.FlipDo(row)
  if not (row and S.ctx.ah) then return end
  -- gear: the next auction of the same one is bid on without waiting for the last to be confirmed (they go fast)
  local more = S.flipBuy and S.flipBuy.row == row and row.live and row.live.kind ~= "commodity"
  if S.quote or S.offer or S.listing or S.checking or (S.flipBuy and not more) then
    CW.Msg("Waiting for the auction house on the last one.", "warn")
    return
  end
  if row.done or row.gone then return end
  local n, pay, _, a, part = CW.FlipOffer(row)
  if not n and more then CW.Msg("Waiting for the auction house on the ones bid on.", "warn") return end
  if not n and AHReady() then
    local dn, dcost, dworth = CW.FlipDirect(row)
    if dn then
      if S.flipReady == row then S.flipReady = nil end
      CW.Log("flip: straight to the price, %d x %d (seen at %s)", dn, row.id, CW.Money(dcost))
      CW.StartPurchase(row.id, dn, dcost)
      if S.quote then
        S.quote.flip = { row = row, worth = dworth, expect = dworth - (CW.FlipFloor(false) or 0), direct = true }
      end
      CW.Changed()
      return
    end
  end
  if not n then
    if not AHReady() then
      -- busy: the check waits and goes as soon as the house is free (CW.PumpFlipWant), ahead of anything in the
      -- background. It used to say "Click again in a moment", 26 times in 30 seconds on 5 Dec.
      S.flipWant = { row = row, at = GetTime() }
      CW.Msg("Checking " .. CW.ItemName(row.id) .. " when the auction house is free.", "dim")
      CW.Changed()
      return
    end
    CW.FlipCheck(row)
    return
  end
  if n == 0 then CW.Msg("Not enough gold for one.", "bad") return end
  S.flipReady = nil
  if row.live.kind == "commodity" then
    CW.StartPurchase(row.id, n, pay)
    if S.quote then
      S.quote.flip = { row = row, worth = row.sell * n, expect = pay, part = part or nil, all = row.live.n, allCost = row.live.cost }
    end
  else
    a.bids = (a.bids or 0) + 1
    local fb = S.flipBuy or { row = row, n = 0 }
    fb.n, fb.a, fb.at = fb.n + 1, a, GetTime()
    S.flipBuy = fb
    CW.Log("flip: buy auction %s of %d x %d for %s", tostring(a.auctionID), a.units, row.id, CW.Money(a.pay))
    MW().AH.BuyAuction(a.auctionID, a.pay)
  end
  CW.Changed()
end

-- A flip's check: is it still there, at what. waited: it waited for the house, so its answer plays the flip sound when
-- there's something to buy (you may have looked away).
function CW.FlipCheck(row, waited)
  if S.flipReady == row then S.flipReady = nil end
  S.checking = { id = row.id, at = GetTime(), flip = row, go = true, waited = waited }
  MW().AH.Search(row.id)
  CW.Changed()
end

-- A check that waited for a busy house: sent the moment it's free, before any search in the background. Dropped after
-- 20 seconds, when you leave, or when the row's done.
local WANT_KEEP = 20
function CW.PumpFlipWant()
  local w = S.flipWant
  if not w then return end
  if not S.ctx.ah or GetTime() - w.at > WANT_KEEP or w.row.done or w.row.gone then
    S.flipWant = nil
    if S.ctx.ah and not (w.row.done or w.row.gone) then CW.Msg("The auction house stayed busy. Press again to check.", "warn") end
    CW.Changed()
    return
  end
  if S.quote or S.offer or S.listing or S.checking or S.flipBuy or not AHReady() then return end
  S.flipWant = nil
  CW.FlipCheck(w.row, true)
end

-- An item auction bought (or the answer that it was).
function CW.FlipBought(auctionID)
  local fb = S.flipBuy
  if not fb then return false end
  local row, live = fb.row, fb.row.live
  -- which of the bids out it was (several go out back to back for gear)
  local a = fb.a
  if auctionID and a.auctionID ~= auctionID then
    a = nil
    for _, x in ipairs(live and live.auctions or {}) do if x.auctionID == auctionID and (x.bids or 0) > 0 then a = x break end end
    if not a then return false end
  end
  a.bids = math.max(0, (a.bids or 1) - 1)
  fb.n = (fb.n or 1) - 1
  if fb.n <= 0 then S.flipBuy = nil end
  a.left = a.left - 1
  row.got, row.spent = (row.got or 0) + a.units, (row.spent or 0) + a.pay
  CW.FlipNoteBuy(row.id, a.units, a.pay)
  if live then
    live.n, live.cost, live.at = live.n - a.units, live.cost - a.pay, GetTime()
    if a.left <= 0 then
      for i, x in ipairs(live.auctions) do if x == a then table.remove(live.auctions, i) break end end
    end
  end
  row.n = live and live.n or 0
  row.cost = live and live.cost or 0
  row.profit = row.sell * row.n - row.cost
  if not (live and #live.auctions > 0) then row.done, row.doneAt, row.live = true, CW.Now(), nil else S.flipReady = row end
  if row.done then S.flipBuy = nil if S.flipReady == row then S.flipReady = CW.FlipBestReady() end end
  CW.Log("flip: bought %d x %d for %s", a.units, row.id, CW.Money(a.pay))
  CW.Msg("Bought " .. a.units .. " " .. CW.ItemName(row.id) .. ": +" .. CW.Money(row.sell * a.units - a.pay) .. " at a vendor", "good")
  return true
end

-- Buying them one after another: each press of the big button (or the next-step key) does the next one.
function CW.FlipRun(on)
  S.flipRun = on and true or nil
  CW.Changed()
end

-- The quick buy button at the bottom of the At the auction house list: the next flip and whether a click does it
-- now. The ready one that makes most first (checked in the last minute), else the next on the list (a click checks it).
-- { row, n, pay, gain, can, why }: can is false while the house is still on the last one (why says so); nil when
-- there's nothing left to flip.
function CW.FlipNext()
  if not S.ctx.ah then return nil end
  local row = CW.FlipBestReady()
  if not row then
    for _, r in ipairs(S.flips and S.flips.rows or {}) do if not (r.done or r.gone) then row = r break end end
  end
  if not row then return nil end
  local out = { row = row }
  local fb = S.flipBuy
  local more = fb and fb.row == row and row.live and row.live.kind ~= "commodity"
  local n, pay, worth = CW.FlipOffer(row)
  if not n then
    n, pay, worth = CW.FlipDirect(row)
    out.direct = n and true or nil
  end
  out.n, out.pay, out.gain = n, pay, n and n > 0 and (worth - pay) or nil
  if S.quote or S.offer or S.listing or S.checking or (fb and not more) then out.why = "the last one"
  elseif not AHReady() then out.why = "the auction house"
  elseif n == 0 then out.why = "gold"
  end
  out.can = out.why == nil
  return out
end

function CW.FlipQuick()
  local a = CW.FlipNext()
  -- a check can wait for a busy house (CW.FlipDo queues it); a buy can't, the game wants the press for that
  local wait = a and (not a.n or a.direct) and a.why == "the auction house"
  if not (a and (a.can or wait)) then return false end
  CW.Log("quick buy: %s %d", a.n and "buy" or (wait and "check when free" or "check"), a.row.id)
  CW.FlipDo(a.row)
  return true
end

-- The big button while buying them one after another: the next one, and where you are in the list.
function CW.FlipRunAction()
  if not (S.flipRun and S.ctx.ah) then return nil end
  local rows = S.flips and S.flips.rows or {}
  local row, k = nil, 0
  for i, r in ipairs(rows) do
    if not (r.done or r.gone) then row, k = r, i break end
  end
  if not row then
    S.flipRun = nil
    CW.Msg("Vendor flips: all done here.", "good")
    return nil
  end
  local n, pay = CW.FlipOffer(row)
  if not n then n, pay = CW.FlipDirect(row) end
  return { kind = "primary", label = "Vendor flips: " .. k .. " of " .. #rows, icon = CW.ItemIcon(row.id),
           sub = (n and n > 0) and ("Buy " .. n .. " " .. CW.ItemName(row.id) .. " for " .. CW.Money(pay))
                 or ("Check " .. CW.ItemName(row.id) .. " is still listed"),
           run = function() CW.FlipDo(row) end }
end

---------------------------------------------------------------------------------------------------------------------
-- What vendor flips have made: bought (units, paid), sold to vendors (units, what the vendor paid, what those had
-- cost), this session and in all. What's still held is kept per character, with what it cost.

local function Tally() return { bought = 0, paid = 0, sold = 0, got = 0, cost = 0 } end
S.flipSession = Tally()

function CW.FlipBook()
  DB.flipBook = DB.flipBook or { life = Tally(), held = {} }
  local b = DB.flipBook
  b.held[CW.Char()] = b.held[CW.Char()] or {}
  return b, b.held[CW.Char()]
end

function CW.FlipNoteBuy(id, n, paid)
  if not (DB and id and n and n > 0) then return end
  local b, held = CW.FlipBook()
  local h = held[id] or { n = 0, paid = 0 }
  held[id] = h
  h.n, h.paid = h.n + n, h.paid + (paid or 0)
  for _, t in ipairs({ b.life, S.flipSession }) do t.bought, t.paid = t.bought + n, t.paid + (paid or 0) end
end

-- n of a held flip sold to a vendor for got: returns what that made over what they cost (nil: not one of the flips).
function CW.FlipNoteSold(id, n, got)
  if not (DB and id and n and n > 0) then return nil end
  local b, held = CW.FlipBook()
  local h = held[id]
  if not (h and h.n > 0) then return nil end
  n = math.min(n, h.n)
  local cost = h.paid * n / h.n
  h.n, h.paid = h.n - n, h.paid - cost
  if h.n <= 0 then held[id] = nil end
  for _, t in ipairs({ b.life, S.flipSession }) do t.sold, t.got, t.cost = t.sold + n, t.got + got, t.cost + cost end
  CW.Log("flip: sold %d x %d to a vendor for %s (cost %s)", n, id, CW.Money(got), CW.Money(cost))
  -- in Marketwright's Your sales too
  local mw = MW()
  -- with what they cost: what you buy that comes straight to your bags sends no mail to take it from
  if mw and mw.Inventory and mw.Inventory.NoteVendorSale then pcall(mw.Inventory.NoteVendorSale, id, n, got, CW.ItemName(id), cost) end
  return got - cost
end

-- What a tally has made: vendors' money for what was sold, less what those cost.
function CW.FlipMade(t) return (t.got or 0) - (t.cost or 0) end

-- Held flips in your bags: { { bag, slot, id, n, value } }, units, what a vendor pays, what they cost. Only whole
-- stacks, and no more of an item than the flips bought (your own of the same item stay).
function CW.FlipSellable()
  local _, held = CW.FlipBook()
  local left, out, units, value, cost = {}, {}, 0, 0, 0
  for id, h in pairs(held) do left[id] = h.n end
  if not next(left) then return out, 0, 0, 0 end
  for bag = 0, NUM_BAG_SLOTS or 4 do
    for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
      local info = C_Container.GetContainerItemInfo(bag, slot)
      local id = info and info.itemID
      local n = info and (info.stackCount or 1) or 0
      if id and (left[id] or 0) >= n and n > 0 and not info.isLocked then
        local sell = CW.SellPrice(id) or 0
        if sell > 0 then
          left[id] = left[id] - n
          out[#out + 1] = { bag = bag, slot = slot, id = id, n = n, value = sell * n, flip = true }
          units, value = units + n, value + sell * n
          local h = held[id]
          cost = cost + h.paid / h.n * n
        end
      end
    end
  end
  return out, units, value, cost
end

-- At a vendor holding flips: one click sells them.
function CW.FlipSellAction()
  if not (S.ctx.merchant and DB) or S.selling then return nil end
  local list, units, value, cost = CW.FlipSellable()
  if units == 0 then return nil end
  return { kind = "primary", label = "Sell " .. units .. " vendor flips", icon = COIN,
           sub = "For " .. CW.Money(value) .. ": +" .. CW.Money(value - cost) .. " over what they cost",
           run = function()
             local l = CW.FlipSellable()
             if #l == 0 then return end
             S.selling = { queue = l, total = #l, done = 0, value = 0, items = 0, flips = true }
             CW.Changed()
           end }
end

-- Sold at a vendor, by any means (this button, a right-click, another addon): a held flip's count in your bags went
-- down while the vendor's open and your money went up by about what the vendor pays. Counted then.
local watch
function CW.FlipWatchStart()
  local _, held = CW.FlipBook()
  watch = { money = GetMoney(), n = {} }
  for id in pairs(held) do watch.n[id] = CW.Count(id) end
end
function CW.FlipWatch()
  if not (watch and S.ctx.merchant) then return end
  local _, held = CW.FlipBook()
  local gone, expect = {}, 0
  for id, before in pairs(watch.n) do
    local now = CW.Count(id)
    if now < before and held[id] then
      local sell = CW.SellPrice(id) or 0
      gone[id] = { n = before - now, sell = sell }
      expect = expect + (before - now) * sell
    end
    watch.n[id] = now
  end
  local money = GetMoney()
  local gained = money - watch.money
  if not next(gone) then
    if gained >= 0 then watch.money = money end
    return
  end
  watch.money = money
  if expect > 0 and gained >= expect * 0.5 then
    local made, units, got = 0, 0, 0
    for id, g in pairs(gone) do
      made = made + (CW.FlipNoteSold(id, g.n, g.n * g.sell) or 0)
      units, got = units + g.n, got + g.n * g.sell
    end
    S.flipSold = S.flipSold or { units = 0, got = 0, made = 0 }
    S.flipSold.units, S.flipSold.got, S.flipSold.made = S.flipSold.units + units, S.flipSold.got + got, S.flipSold.made + made
  elseif expect == 0 then
    for id in pairs(gone) do CW.Msg(CW.ItemName(id) .. ": a vendor pays nothing for it.", "bad") end
  end
  CW.Changed()
end

-- Something used from your bags at a vendor (a right-click, Craftwright's sell button, another addon): what, kept a
-- moment, so a vendor refusing it ("doesn't want that item") knows which item it was. After the call, the slot still
-- holds it when the vendor didn't take it.
if hooksecurefunc and C_Container and C_Container.UseContainerItem then
  pcall(hooksecurefunc, C_Container, "UseContainerItem", function(bag, slot)
    if not (S.ctx and S.ctx.merchant) then return end
    local info = C_Container.GetContainerItemInfo(bag, slot)
    if info and info.itemID then S.lastUse = { id = info.itemID, t = GetTime() } end
  end)
end

-- A vendor closed: what was sold there, said once.
function CW.FlipWatchEnd()
  CW.FlipWatch()
  watch = nil
  local sd = S.flipSold
  S.flipSold = nil
  if sd and sd.units > 0 then
    CW.Say("vendor flips: sold " .. sd.units .. " for " .. CW.Money(sd.got) .. ", +" .. CW.Money(sd.made)
      .. " over what they cost. This session +" .. CW.Money(CW.FlipMade(S.flipSession)) .. ", in all +"
      .. CW.Money(CW.FlipMade(CW.FlipBook().life)) .. ".")
  end
end

-- In /cw flips: the best of them in chat.
-- What flips have made, in a line: this session's and all of it, and what's still held to sell.
function CW.FlipBookText()
  local b, held = CW.FlipBook()
  local hn, hp = 0, 0
  for _, h in pairs(held) do hn, hp = hn + h.n, hp + h.paid end
  local ses, life = S.flipSession, b.life
  local parts = { "this session +" .. CW.Money(CW.FlipMade(ses)) .. " (" .. ses.sold .. " sold)",
                  "in all +" .. CW.Money(CW.FlipMade(life)) .. " (" .. life.sold .. " sold for " .. CW.Money(life.got) .. ")" }
  if hn > 0 then parts[#parts + 1] = hn .. " bought and not sold yet (" .. CW.Money(hp) .. ")" end
  return "made " .. table.concat(parts, "; ")
end

function CW.SayFlips()
  -- at the auction house: the list beside the window comes back if you closed it
  if S.ctx.ah and S.shopClosed then S.shopClosed = nil CW.Changed() end
  local b = CW.FlipBook()
  if b.life.bought > 0 then CW.Say("vendor flips " .. CW.FlipBookText() .. ".") end
  if not CW.FlipsOn() then CW.Say("vendor flips are off. They're in the settings (the cog in /cw).") return end
  CW.FindFlips(function(fl)
    if fl.missing then CW.Say("vendor flips come from Marketwright's scans, and there are none saved yet.") return end
    local from = fl.scanAt and (" (your scan " .. CW.Ago(fl.scanAt) .. ")") or ""
    local later = fl.unknown > 0 and (" " .. (fl.unknown == 1 and "1 item's vendor price isn't" or (fl.unknown .. " items' vendor prices aren't"))
      .. " loaded yet: /cw flips again in a few seconds.") or ""
    if fl.count == 0 then
      CW.Say("nothing on the auction house under what a vendor pays by enough (" .. CW.FlipFloorText() .. ")" .. from .. "." .. later)
      return
    end
    CW.Say(fl.count .. (fl.count == 1 and " item" or " items") .. " listed under what a vendor pays, +" .. CW.Money(fl.total)
      .. " in all" .. from .. ":")
    for i = 1, math.min(10, #fl.rows) do
      local r = fl.rows[i]
      local name = CW.ItemName(r.id)
      if r.done then
        CW.Say("  " .. name .. ": bought " .. (r.got or 0) .. ".")
      elseif r.n then
        CW.Say("  " .. name .. ": " .. r.n .. " for " .. CW.Money(r.cost) .. ", a vendor pays " .. CW.Money(r.sell * r.n)
          .. " (+" .. CW.Money(r.profit) .. ")")
      else
        CW.Say("  " .. name .. ": from " .. CW.Money(r.low) .. " each, a vendor pays " .. CW.Money(r.sell) .. " (+"
          .. CW.Money(r.profit) .. " each)")
      end
    end
    CW.Say((fl.count > 10 and (fl.count - 10 .. " more. ") or "") .. "At the auction house, the list beside Craftwright buys them." .. later)
  end)
end

---------------------------------------------------------------------------------------------------------------------
-- Crafting and learning

function CW.Craft(spell, n, material)
  if S.crafting or n <= 0 then return end
  CW.Commit("crafting")
  S.lastRun = nil
  S.crafting = { spell = spell, total = n, done = 0, at = GetTime(), lastAt = GetTime(), material = material or nil }
  CW.Log("craft %d x %s", n, CW.RecipeName(spell))
  C_TradeSkillUI.CraftRecipe(spell, n)
end

function CW.TrainerService(spell)
  if not (S.ctx.trainer and GetNumTrainerServices and GetTrainerServiceInfo) then return nil end
  local want = CW.SpellName(spell) or CW.RecipeName(spell)
  local forever = (select(4, GetBuildInfo()) or 0) < 20000
  for i = 1, GetNumTrainerServices() or 0 do
    local name, a, b = GetTrainerServiceInfo(i)
    local kind = forever and a or b
    if name == want and (kind == "available" or kind == "used" or kind == "unavailable") then
      return i, GetTrainerServiceCost and GetTrainerServiceCost(i) or 0, kind
    end
  end
end

local replanSoon = false
local function Learned(spell)
  if not spell then return end
  local mine = DB.learned[CW.Char()] or {}
  DB.learned[CW.Char()] = mine
  mine[spell] = true
  if S.learning and S.learning[spell] then
    S.learning[spell] = nil
    S.learnedNow = (S.learnedNow or 0) + 1
    if not next(S.learning) then
      CW.Msg("Learned " .. S.learnedNow .. (S.learnedNow == 1 and " recipe." or " recipes."), "good")
      S.learning, S.learnedNow = nil, nil
    end
  end
  if not replanSoon then
    replanSoon = true
    C_Timer.After(0.4, function() replanSoon = false CW.Replan() end)
  end
end
CW.Learned = Learned

-- The trainer's window just opened and its list hasn't come from the server yet: don't judge the trainer by it.
function CW.TrainerLoading()
  return S.ctx.trainer and S.trainerAt and GetTime() - S.trainerAt < 2
    and (GetNumTrainerServices and GetNumTrainerServices() or 0) == 0 or false
end

-- Every recipe the route still has to learn that this trainer teaches now: { {spell, i, cost} } in route order,
-- their total cost, and how many it teaches only at a higher skill.
function CW.TrainerLearnable()
  local list, cost, later, seen = {}, 0, 0, {}
  if not (S.ctx.trainer and S.plan) then return list, cost, later end
  for _, st in ipairs(S.plan.steps) do
    for _, l in ipairs(CW.StepLearns(st)) do
      local spell = l.spell
      if l.src.kind ~= "item" and not seen[spell] then
        seen[spell] = true
        local i, c, kind = CW.TrainerService(spell)
        if kind == "available" then
          list[#list + 1] = { spell = spell, i = i, cost = c or 0 }
          cost = cost + (c or 0)
        elseif kind == "used" then
          C_Timer.After(0, function() Learned(spell) end)
        elseif kind == "unavailable" then
          later = later + 1
        end
      end
    end
  end
  return list, cost, later
end

-- Learns them all in one press: what you can afford, in route order. Highest index first, so buying one doesn't
-- move the ones still to buy.
function CW.LearnAll()
  local list = CW.TrainerLearnable()
  if #list == 0 then return end
  local money, buy, total = GetMoney(), {}, 0
  for _, e in ipairs(list) do
    if total + e.cost <= money then buy[#buy + 1] = e total = total + e.cost end
  end
  if #buy == 0 then CW.Msg("Not enough gold to learn any of them.", "bad") return end
  table.sort(buy, function(a, b) return a.i > b.i end)
  S.learning, S.learnedNow = {}, 0
  local names = {}
  for _, e in ipairs(buy) do
    S.learning[e.spell] = true
    BuyTrainerService(e.i)
    names[#names + 1] = CW.RecipeName(e.spell)
    CW.Log("learn %s (service %d, %s)", CW.RecipeName(e.spell), e.i, CW.Money(e.cost))
  end
  if #buy < #list then CW.Msg("Learned what you can afford: " .. #buy .. " of " .. #list .. ".", "warn")
  else CW.Msg("Learning " .. table.concat(names, ", ") .. " (" .. CW.Money(total) .. ").", "good") end
end

-- The next rank of your profession at this trainer (Journeyman, Expert, Artisan), when you're at your cap and the
-- target is above it: its service index and cost.
-- The next rank in this trainer's list, in any state: its index and state ("available", "unavailable": your level
-- is too low; "used"). nil when this trainer doesn't train it.
function CW.RankListed()
  if not (S.ctx.trainer and S.prof and S.max) then return nil end
  if not (GetNumTrainerServices and GetTrainerServiceInfo) then return nil end
  local want = CW.RANKS[S.max]
  local skill = S.prof.skill:lower()
  local forever = (select(4, GetBuildInfo()) or 0) < 20000
  for i = 1, GetNumTrainerServices() or 0 do
    local name, a, b, _, r5 = GetTrainerServiceInfo(i)
    local kind = forever and a or b
    local rankText = ((forever and r5 or a) or ""):lower()
    local n = (name or ""):lower()
    local req = GetTrainerServiceSkillReq and GetTrainerServiceSkillReq(i)
    local ours = not req or req == "" or req:lower() == skill
    local w = want and want:lower()
    if ours and (n == skill or (w and n:find(w, 1, true) and n:find(skill, 1, true))
        or (w and rankText == w and n:find(skill, 1, true))) then
      return i, kind
    end
  end
end

function CW.RankService()
  if not (S.ctx.trainer and S.prof and S.rank and S.max and S.target) then return nil end
  if S.rank < S.max or S.target <= S.max then return nil end
  if not (GetNumTrainerServices and GetTrainerServiceInfo) then return nil end
  local want = CW.RANKS[S.max]
  local skill = S.prof.skill:lower()
  local forever = (select(4, GetBuildInfo()) or 0) < 20000
  for i = 1, GetNumTrainerServices() or 0 do
    local name, a, b, _, r5 = GetTrainerServiceInfo(i)
    local kind = forever and a or b
    local rankText = ((forever and r5 or a) or ""):lower()
    local n = (name or ""):lower()
    local req = GetTrainerServiceSkillReq and GetTrainerServiceSkillReq(i)
    local ours = not req or req == "" or req:lower() == skill
    local w = want and want:lower()
    if kind == "available" and ours and (n == skill or (w and n:find(w, 1, true) and n:find(skill, 1, true))
        or (w and rankText == w and n:find(skill, 1, true))) then
      return i, GetTrainerServiceCost and GetTrainerServiceCost(i) or 0
    end
  end
end

-- At a trainer of your profession: learn what the route needs from it, and the next rank if you're at your cap,
-- without a click (setting). Once per visit.
function CW.AutoLearn()
  if not (DB.autoLearn and S.ctx.trainer and S.prof and S.plan and CW.UI.Shown()) or S.autoLearned then return end
  if IsTradeskillTrainer and not IsTradeskillTrainer() then
    S.autoLearned = true
    CW.Log("trainer: not a profession trainer, nothing to learn")
    return
  end
  -- every service listed, so what's learned and what's too high can be told apart
  if GetTrainerServiceTypeFilter and SetTrainerServiceTypeFilter then
    for _, k in ipairs({ "available", "unavailable", "used" }) do
      if not GetTrainerServiceTypeFilter(k) then pcall(SetTrainerServiceTypeFilter, k, 1) end
    end
  end
  -- the list comes from the server and can be empty for a moment; TRAINER_UPDATE tries again
  local n = GetNumTrainerServices and GetNumTrainerServices() or 0
  if n == 0 then CW.Log("trainer: list not loaded yet") return end
  S.autoLearned = true
  local ri, rcost = CW.RankService()
  CW.Log("trainer: %d services, rank service %s, route recipes here %d", n, tostring(ri), #(CW.TrainerLearnable()))
  if ri then
    if GetMoney() >= (rcost or 0) then
      BuyTrainerService(ri)
      S.trainedRank = GetTime()
      CW.Notify("Trained " .. (CW.RANKS[S.max] or "the next rank") .. " " .. S.prof.skill .. " (" .. CW.Money(rcost) .. ").")
      CW.Log("trained rank (service %d, %s)", ri, CW.Money(rcost))
      C_Timer.After(1, CW.Replan)
    else
      CW.Msg("Not enough gold to train " .. (CW.RANKS[S.max] or "the next rank") .. ".", "bad")
    end
  end
  local list = CW.TrainerLearnable()
  if #list > 0 then CW.LearnAll() end
end

---------------------------------------------------------------------------------------------------------------------
-- A run of crafts ended before it was done: why ("bags", "stalled", "interrupted"), and what to do about it.
function CW.CraftStopped(reason)
  local c = S.crafting
  if not c then return end
  S.crafting = nil
  local err = S.lastError
  if reason ~= "bags" and err and GetTime() - err.t < 1.5 and err.full then reason = "bags" end
  S.lastRun = { spell = c.spell, done = c.done, total = c.total, reason = reason }
  CW.Log("crafting stopped (%s) after %d of %d", reason, c.done, c.total)
  local where = c.done .. " of " .. c.total
  if reason == "bags" then
    if S.ctx.merchant then CW.Notify("Bags full after " .. where .. ". Sell your crafts here, then resume.")
    else CW.Notify("Bags full after " .. where .. ". Sell or bank, then resume.") end
  else
    CW.Msg("Crafting stopped after " .. where .. ". Press to resume.", "warn")
  end
  C_Timer.After(0.6, CW.Replan)
  CW.Changed()
end

-- The crafting button pressed while it says crafting: if you're not casting, it isn't.
function CW.CheckCraft()
  local c = S.crafting
  if c and not (UnitCastingInfo and UnitCastingInfo("player")) then CW.CraftStopped("stalled") end
end

-- The action: the one thing to do next. { kind, label, sub, icon, run, key, progress }
-- kind: "primary" (do it), "confirm"/"warn" (spend gold), "busy" (under way), "info" (you have to do something)
-- key: false when the keybind must not run it (only a click).

local function Info(label, sub, icon) return { kind = "info", label = label, sub = sub, icon = icon } end

-- At the auction house with crafts to list: check the price, then list them.
-- Listing one craft: check its price first, then list. nil when undercutting would go under what a vendor pays.
function CW.ListRowAction(t)
  local name, icon = CW.ItemName(t.id), CW.ItemIcon(t.id)
  local days = t.perDay and t.perDay > 0 and (t.have / t.perDay) or nil
  local pace = t.perDay and t.perDay > 0 and ("about " .. math.max(1, math.floor(t.perDay + 0.5)) .. " of yours sell a day") or "sales not known yet"
  if DB.listAll and days and days >= 1.5 then pace = pace .. ", " .. math.floor(days + 0.5) .. " days for these" end
  local unit = CW.ListPrice(t)
  if unit == nil then
    return { kind = "primary", label = "Check the price of " .. name, sub = "To list " .. t.n .. ": " .. pace, icon = icon,
             run = function() CW.CheckListPrice(t.id) end }
  elseif unit then
    local dep = MW().AH.Deposit(t.id, t.n, unit)
    return { kind = "primary", label = "List " .. t.n .. " " .. name, icon = icon,
             sub = CW.Money(unit) .. " each" .. (dep and dep > 0 and (", deposit " .. CW.Money(dep)) or "") .. ". " .. pace,
             run = function() CW.ListNow(t, unit) end }
  end
end

function CW.ListAction()
  if not S.ctx.ah then return nil end
  for _, t in ipairs(CW.Listables()) do
    local a = CW.ListRowAction(t)
    if a then return a end
  end
end

---------------------------------------------------------------------------------------------------------------------
-- At the auction house: everything to do there from here on, as one list. It's worked out when you arrive (after the
-- price check that starts then) and kept as it is while you're there, so the button doesn't jump between steps as
-- prices and your bags change. Crafts to list first; then by step, the recipe to buy and the materials that step is
-- the first to need, as many as every step from here needs (setting buyAhead; off, just this step's), less what you
-- hold. The button does them in order, a click each; a click on a row in the list does that one. Once all are done
-- it's worked out again, in case the route changed (the AH ran out of something, say): anything new shows then.

local AH_REBUILDS = 3

-- What the route from here needs of each material, through step `last` (all of them by default), with the spare for
-- chancy steps; made materials as their raw ones: { need = { [id] = n }, first = { [id] = step }, usedBy = { [id] =
-- { step, ... } }, recipes = { [recipe item] = { step, spell, price } } } (recipe items to buy at the AH, not held).
function CW.ForwardNeeds(last)
  local plan = S.plan
  local need, first, usedBy, recipes = {}, {}, {}, {}
  local out = { need = need, first = first, usedBy = usedBy, recipes = recipes }
  if not plan then return out end
  local steps = plan.steps
  last = math.min(last or #steps, #steps)
  local function add(id, n, i)
    need[id] = (need[id] or 0) + n
    first[id] = first[id] or i
    usedBy[id] = usedBy[id] or {}
    if usedBy[id][#usedBy[id]] ~= i then usedBy[id][#usedBy[id] + 1] = i end
  end
  for i = 1, last do
    local st = steps[i]
    for _, l in ipairs(CW.StepLearns(st)) do
      local src = l.src
      if src and src.kind == "item" and src.item and src.from == "auction" and not recipes[src.item] then
        local bags, bank, mail = CW.Held(src.item)
        if bags + bank + mail == 0 then recipes[src.item] = { step = i, spell = l.spell, price = src.price } end
      end
    end
    local r = K.Known.Recipe(st.spell)
    local crafts = math.ceil((st.crafts or 0) + math.sqrt(st.var or 0) - 1e-9)
    for j = 1, #(r and r.reagents or {}), 2 do
      local id, qty = r.reagents[j], r.reagents[j + 1] * crafts
      local mk = st.make and st.make[id]
      local ir = mk and K.Known.Recipe(mk.spell)
      if ir then
        local n = math.ceil(mk.per * crafts - 1e-9)
        for k = 1, #ir.reagents, 2 do add(ir.reagents[k], ir.reagents[k + 1] * n, i) end
      else
        add(id, qty, i)
      end
    end
  end
  return out
end

-- What Craftwright bought that the route no longer needs (it changed, or it's done), worth selling back on the AH:
-- { { id, n = in your bags, total, have } }. Not what you bought from a vendor, nor what sells for no more than a
-- vendor pays.
-- The profession something was bought for: as noted when bought, else the one of yours that uses it (this one first).
function CW.BoughtFor(id, skillOf)
  local s = (skillOf or CW.PaidFor())[id]
  if s then return s end
  local first
  for _, p in ipairs(CW.Professions()) do
    for _, r in ipairs(K.Known.Recipes(p.skill)) do
      for j = 1, #(r.reagents or {}), 2 do
        if r.reagents[j] == id then
          if S.prof and p.skill == S.prof.skill then return p.skill end
          first = first or p.skill
        end
      end
    end
  end
  return first or (S.prof and S.prof.skill)
end

function CW.Leftovers(anySkill)
  local paid = CW.Paid()
  if not next(paid) then return {} end
  local need = (S.plan and S.prof) and CW.ForwardNeeds().need or {}
  local skillOf = CW.PaidFor()
  local out = {}
  for id, p in pairs(paid) do
    -- bought for another profession's route: that one's to judge (unless asked for all)
    if not anySkill and S.prof and CW.BoughtFor(id, skillOf) ~= S.prof.skill then p = 0 end
    local bags, bank, mail = CW.Held(id)
    local extra = math.min(p, bags + bank + mail) - (need[id] or 0)
    if extra > 0 and not CW.Vendor(id) then
      local m = CW.Market(id)
      local vendor = CW.SellPrice(id) or 0
      if not (m and m.lowest * 0.95 <= vendor) then
        out[#out + 1] = { id = id, n = math.min(extra, bags), total = extra, have = bags, vendor = vendor,
                          perDay = CW.MyDemand(id), leftover = true }
      end
    end
  end
  table.sort(out, function(a, b) return a.id < b.id end)
  return out
end

-- The job (making to sell) the plan is on now: its spell, or false.
local function JobNow()
  local p = S.plan
  return p and p.job and p.steps and p.steps[1] and p.steps[1].spell or false
end

function CW.BuildAHList()
  local rows = {}
  for _, t in ipairs(CW.Listables()) do
    rows[#rows + 1] = { kind = "list", id = t.id, n = t.n, head = "To list" }
  end
  local plan = S.plan
  local function leftovers()
    -- what a craft of yours makes more from than selling it back (the money list's orange rows) isn't sold back
    local better = {}
    local okP, prow = pcall(function() return CW.Profit and CW.Profit.Find("me") or {} end)
    for _, r in ipairs(okP and prow or {}) do
      if r.fromHeld then for _, m in ipairs(r.mats or {}) do better[m.id] = true end end
    end
    for _, t in ipairs(CW.Leftovers()) do
      if t.n > 0 and not better[t.id] then
        rows[#rows + 1] = { kind = "sell", id = t.id, n = t.n, head = "Bought, not needed now: sell back" }
      end
    end
  end
  if not (plan and S.prof) then leftovers() return { rows = rows, job = JobNow() } end
  local steps = plan.steps
  local last = (DB.buyAhead and not plan.job) and #steps or math.min(1, #steps)
  local rn = CW.ForwardNeeds(last)
  local need, first, usedBy, recipes = rn.need, rn.first, rn.usedBy, rn.recipes
  local buys = {}
  WithPrices(S.prof.skill, function()
    for id, n in pairs(need) do
      local bags, bank, mail = CW.Held(id)
      local short = n - bags - bank - mail
      if short > 0 then
        local _, kind = K.Plan.Source(id)
        if kind == "auction" then buys[#buys + 1] = { id = id, n = short } end
      end
    end
  end)
  table.sort(buys, function(a, b)
    if first[a.id] ~= first[b.id] then return first[a.id] < first[b.id] end
    return a.id < b.id
  end)
  for i = 1, last do
    local st = steps[i]
    local head = st.job and ("To sell: " .. CW.RecipeName(st.spell)) or (st.from .. "-" .. st.to .. "  " .. CW.RecipeName(st.spell))
    for id, rc in pairs(recipes) do
      if rc.step == i then rows[#rows + 1] = { kind = "recipe", id = id, n = 1, spell = rc.spell, cost = rc.price, head = head } end
    end
    for _, b in ipairs(buys) do
      if first[b.id] == i then
        local cost, listed = CW.BuyCost(b.id, b.n)
        local row = { kind = "buy", id = b.id, n = b.n, want = b.n, cost = cost, head = head, steps = {}, first = i }
        for _, k in ipairs(usedBy[b.id]) do
          local sk = steps[k]
          row.steps[#row.steps + 1] = sk.job and CW.RecipeName(sk.spell) or (sk.from .. "-" .. sk.to .. " " .. CW.RecipeName(sk.spell))
        end
        if listed and listed < b.n then
          row.n, row.few = listed, true
          if listed <= 0 then row.none = true end
          row.cost = listed > 0 and CW.BuyCost(b.id, listed) or nil
        end
        rows[#rows + 1] = row
      end
    end
  end
  leftovers()
  CW.Log("ah list: %d rows", #rows)
  return { rows = rows, job = JobNow() }
end

-- Rows still to do: not done, and not one the AH has none of.
local function Pending(row) return not (row.done or row.none or row.skip) end

-- The list while you're at the AH (nil elsewhere, or while the price check runs).
function CW.AHList()
  if not (S.ctx.ah and CW.ready) or (S.refresh and not S.refresh.money) then return nil end
  local L = S.ahList
  -- a job started, stopped or finished while you're here: what it needs is different now (otherwise the list stays
  -- as it was when you came, whatever re-plans from new prices say)
  if L and L.job ~= JobNow() then
    local old = L
    L = CW.BuildAHList()
    L.rebuilds = (old.rebuilds or 0) + 1
    S.ahList = L
    CW.Log("ah list: the job changed, worked out again")
  end
  if not L then
    L = CW.BuildAHList()
    L.rebuilds = 0
    S.ahList = L
  end
  return L
end

function CW.AHNext(L)
  for _, row in ipairs(L and L.rows or {}) do
    if Pending(row) then return row end
  end
end

-- Work the list out again from what the route needs now. Rows already done stay done.
function CW.RebuildAHList()
  local old = S.ahList
  S.ahList = nil
  local L = CW.AHList()
  if L and old then L.rebuilds = (old.rebuilds or 0) + 1 end
  CW.Changed()
  return L
end

-- A row gone through (bought, listed, a recipe bought): ticked off.
function CW.AHDone(kind, id, n)
  local L = S.ahList
  if not L then return end
  for _, row in ipairs(L.rows) do
    if row.kind == kind and row.id == id and not row.done then
      row.got = (row.got or 0) + (n or row.n)
      if row.got >= row.n then row.done = true end
      break
    end
  end
end

-- What a row's press does.
function CW.AHRowAction(row)
  local name, icon = CW.ItemName(row.id), CW.ItemIcon(row.id)
  if row.kind == "sell" then
    local t
    for _, x in ipairs(CW.Leftovers()) do if x.id == row.id then t = x end end
    if not (t and t.n > 0) then row.done = true return nil end
    local a = CW.ListRowAction(t)
    if not a then row.skip = "a vendor pays more than undercutting would" end
    if a then a.sub = "Sell back: " .. a.sub end
    return a
  elseif row.kind == "list" then
    local t = CW.ToList(row.id)
    if not t then row.done = true return nil end
    local a = CW.ListRowAction(t)
    if not a then row.skip = "a vendor pays more than undercutting would" end
    return a
  elseif row.kind == "recipe" then
    return { kind = "primary", label = "Find " .. name, icon = icon, row = row,
             sub = "To learn " .. CW.RecipeName(row.spell) .. (row.cost and (". About " .. CW.Money(row.cost)) or ""),
             run = function() CW.FindRecipe(row.id) end }
  end
  local left = row.n - (row.got or 0)
  return { kind = "primary", label = "Buy " .. left .. " " .. name, icon = icon, row = row,
           sub = (row.cost and ("About " .. CW.Money(row.cost * left / row.n)) or "The price shows before you pay")
                 .. (row.few and (". Only " .. row.n .. " listed") or ((row.first or 1) > 1 and ". For later steps" or "")),
           run = function()
             CW.BuyNext({ id = row.id, n = left, cost = row.cost and row.cost * left / row.n }, 1)
           end }
end

-- Doing one row from the list (a click on it).
function CW.AHDo(row)
  if row and row.kind == "flip" then return CW.FlipDo(row) end
  if not (row and S.ctx.ah) or S.quote or S.offer or S.listing or S.checking then return end
  if not Pending(row) then return end
  local a = CW.AHRowAction(row)
  if a and a.run then a.run() end
  CW.Changed()
end

-- The button at the AH: the list's next row, with where you are in it.
function CW.AHAction()
  local L = CW.AHList()
  if not L then return nil end
  local row = CW.AHNext(L)
  if not row and (L.rebuilds or 0) < AH_REBUILDS and not L.checked then
    -- all done: anything the route needs now that wasn't on the list?
    L.checked = true
    local rebuilt = CW.RebuildAHList()
    rebuilt.checked = not CW.AHNext(rebuilt)
    L = rebuilt
    row = CW.AHNext(L)
  end
  if not row then return nil end
  local a = CW.AHRowAction(row)
  if not a then return CW.AHAction() end
  local todo, at = 0, 0
  for i, r in ipairs(L.rows) do
    if not (r.none or r.skip) then
      todo = todo + 1
      if r == row then at = todo end
    end
  end
  if todo > 1 and row.kind == "buy" then
    a.sub = a.label .. ". " .. a.sub
    a.label = "Buy all: " .. at .. " of " .. todo
  elseif todo > 1 then
    a.sub = at .. " of " .. todo .. " here  ·  " .. a.sub
  end
  return a
end

-- "Go to Vhan" / "85 yd, about 12 sec · Journeyman Tailor · to learn Silk Headband"
local function GoAction(place, kind, why, icon, label)
  local parts = { CW.DistanceText(place.dist) or ("in " .. CW.MapName(place.uiMap)) }
  if why then parts[#parts + 1] = why end
  if place.sub then parts[#parts + 1] = place.sub end
  place.why = why
  return { kind = "primary", label = label or ("Go to " .. place.name), sub = table.concat(parts, "  ·  "), icon = icon or BAG,
           run = function() S.autoOff = nil CW.GoTo(place, kind) end, go = { place = place, kind = kind } }
end

-- What the steps after this one need from the auction house too, as far as your skill cap (the trainer is the next
-- trip then anyway), less what you hold: bought while you're there, so it's one trip. A little spare for chancy steps,
-- the same as the step you're on. Setting: buyAhead.
function CW.LegBuys()
  if not (DB.buyAhead and S.plan and not S.plan.job and S.prof) then return {} end
  local need = {}
  local function add(id, n) need[id] = (need[id] or 0) + n end
  for i, st in ipairs(S.plan.steps) do
    if i > 1 and S.max and st.from >= S.max then break end
    local r = K.Known.Recipe(st.spell)
    local crafts = math.ceil((st.crafts or 0) + math.sqrt(st.var or 0) - 1e-9)
    for j = 1, #(r and r.reagents or {}), 2 do
      local id, qty = r.reagents[j], r.reagents[j + 1] * crafts
      local mk = st.make and st.make[id]
      local ir = mk and K.Known.Recipe(mk.spell)
      if ir then
        local n = math.ceil(mk.per * crafts - 1e-9)
        for k = 1, #ir.reagents, 2 do add(ir.reagents[k], ir.reagents[k + 1] * n) end
      else
        add(id, qty)
      end
    end
  end
  local out = {}
  WithPrices(S.prof.skill, function()
    for id, n in pairs(need) do
      local bags, bank, mail = CW.Held(id)
      local short = n - bags - bank - mail
      if short > 0 then
        local unit, kind = K.Plan.Source(id)
        if kind == "auction" then out[#out + 1] = { id = id, n = short, unit = unit } end
      end
    end
  end)
  table.sort(out, function(a, b) return a.id < b.id end)
  return out
end

-- Crafts waiting to be listed and you're not at the auction house: go there (why: what makes it time to).
function CW.ListTrip(why)
  if S.ctx.ah then return nil end
  local n, t = CW.ToListCount()
  if n <= 0 then return nil end
  local ah = CW.Auctioneer()
  local what = (n == t.n) and (n .. " " .. CW.ItemName(t.id)) or (n .. " crafts")
  if ah then return GoAction(ah, "ah", "list " .. what .. (why and (": " .. why) or ""), CW.ItemIcon(t.id), "Go to the auction house") end
  return Info("List " .. what .. " at the auction house", why and ("Your " .. why) or "Open the auction house, then press again", CW.ItemIcon(t.id))
end

local function CraftAction(spell, n, sub, material)
  local skill = S.prof.skill
  if S.needStation then
    local stn = CW.Station(S.needStation)
    if stn and stn.dist and stn.dist > 6 then
      return GoAction(stn, "station", "to craft " .. CW.RecipeName(spell), CW.RecipeIcon(spell), "Go to " .. (S.needStation == "forge" and "a forge" or "an anvil"))
    end
  end
  if not CW.ProfessionOpen() then
    local up = CW.UI.Shown()
    -- Opening a profession needs a click or a key press, so the button does it (with no window while Craftwright is up).
    if S.opening then
      return { kind = "busy", label = "Getting " .. skill .. " ready", sub = "Then craft " .. n, icon = S.prof.icon }
    end
    return { kind = "primary", label = "Open " .. skill, sub = up and ("No window will show. Then craft " .. n) or ("Then press again to craft " .. n),
             icon = S.prof.icon, run = function() CW.OpenProfession(skill, up) end }
  end
  local last = S.lastRun
  if last and last.spell == spell then
    return { kind = "primary", label = "Resume: craft " .. n .. " " .. CW.RecipeName(spell),
             sub = "Stopped after " .. last.done .. " of " .. last.total .. (last.reason == "bags" and " (bags were full)" or ""),
             icon = CW.RecipeIcon(spell), run = function() CW.Craft(spell, n, material) end }
  end
  return { kind = "primary", label = "Craft " .. n .. " " .. CW.RecipeName(spell), sub = sub, icon = CW.RecipeIcon(spell),
           run = function() CW.Craft(spell, n, material) end }
end

function CW.Action()
  S.cur = nil
  if S.selling then
    local s = S.selling
    return { kind = "busy", label = s.flips and "Selling vendor flips" or "Selling crafts", sub = s.items .. " sold so far", icon = COIN,
             progress = s.total > 0 and s.done / s.total or 0 }
  end
  local fsa = CW.FlipSellAction()
  if fsa then return fsa end
  if S.taking then
    local t = S.taking
    return { kind = "busy", label = "Taking from the bank", sub = t.text, icon = BAG,
             progress = t.total > 0 and t.done / t.total or 0 }
  end
  if S.mailTaking then
    local t = S.mailTaking
    return { kind = "busy", label = "Taking from your mailbox", sub = t.text, icon = BAG,
             progress = (t.total or 0) > 0 and math.min(1, t.took / t.total) or nil }
  end
  if S.crafting then
    local c = S.crafting
    return { kind = "busy", label = "Crafting " .. c.done .. " of " .. c.total, sub = CW.RecipeName(c.spell) .. " · move to stop",
             icon = CW.RecipeIcon(c.spell), progress = c.total > 0 and c.done / c.total or 0, run = CW.CheckCraft, key = false }
  end
  local q = S.quote
  if q then
    local name = CW.ItemName(q.id)
    local shop = q.shop and ShopLabel()
    if q.confirmed then return { kind = "busy", label = shop or ("Buying " .. q.n .. " " .. name), sub = shop and ("Buying " .. q.n .. " " .. name) or "Waiting for the auction house", icon = CW.ItemIcon(q.id) } end
    if not q.total then return { kind = "busy", label = shop or "Getting a price", sub = shop and ("Getting a price: " .. q.n .. " " .. name) or (q.n .. " " .. name), icon = CW.ItemIcon(q.id) } end
    if q.auto then return { kind = "busy", label = shop or ("Buying " .. q.n .. " " .. name), sub = "Paying " .. CW.Money(q.total) .. ": " .. q.n .. " " .. name, icon = CW.ItemIcon(q.id) } end
    if q.flip then
      return { kind = "confirm", label = "Pay " .. CW.Money(q.total) .. ": " .. q.n .. " " .. name,
               sub = "A vendor pays " .. CW.Money(q.flip.worth) .. ": +" .. CW.Money(q.flip.worth - q.total) .. ". Click to buy.",
               icon = CW.ItemIcon(q.id), run = CW.ConfirmPurchase, key = false }
    end
    local rose = q.expect and q.expect > 0 and q.total > q.expect * 1.25
    return { kind = rose and "warn" or "confirm", label = "Pay " .. CW.Money(q.total) .. ": " .. q.n .. " " .. name,
             sub = rose and ("Up " .. math.floor((q.total / q.expect - 1) * 100 + 0.5) .. "% since the last look. Click to buy.")
                       or (CW.Money(q.total / q.n) .. " each. Click to buy."),
             icon = CW.ItemIcon(q.id), run = CW.ConfirmPurchase, key = not rose }
  end
  local ls = S.listing
  if ls then
    local name = CW.ItemName(ls.id)
    if ls.confirm then
      return { kind = "warn", label = "Confirm: list " .. ls.n .. " " .. name, sub = CW.Money(ls.unit) .. " each is far under the usual. Click to list.",
               icon = CW.ItemIcon(ls.id), run = CW.ConfirmList, key = false }
    end
    return { kind = "busy", label = "Listing " .. ls.n .. " " .. name, sub = "Waiting for the auction house", icon = CW.ItemIcon(ls.id) }
  end
  if S.checking then
    return { kind = "busy", label = "Checking the price of " .. CW.ItemName(S.checking.id), sub = "On the auction house", icon = CW.ItemIcon(S.checking.id) }
  end
  local o = S.offer
  if o then
    local name = CW.ItemName(o.id)
    if o.confirmed then return { kind = "busy", label = "Buying " .. name, sub = "Waiting for the auction house", icon = CW.ItemIcon(o.id) } end
    if not o.l then return { kind = "busy", label = "Looking for " .. name, sub = "On the auction house", icon = CW.ItemIcon(o.id) } end
    return { kind = "confirm", label = "Pay " .. CW.Money(o.l.buyout) .. ": " .. name, sub = "The cheapest one listed. Click to buy.",
             icon = CW.ItemIcon(o.id), run = CW.BuyOffer, key = false }
  end
  if S.flipBuy then
    local fb = S.flipBuy
    local id = fb.row.id
    -- gear: the next one can be bid on while the last is out
    local n, pay, worth = CW.FlipOffer(fb.row)
    if n and n > 0 and fb.row.live and fb.row.live.kind ~= "commodity" then
      return { kind = "confirm", label = "Buy " .. n .. " more " .. CW.ItemName(id) .. " for " .. CW.Money(pay),
               sub = "A vendor pays " .. CW.Money(worth) .. ": +" .. CW.Money(worth - pay) .. ". " .. fb.n .. " bid on, waiting for the house",
               icon = CW.ItemIcon(id), run = function() CW.FlipDo(fb.row) end }
    end
    return { kind = "busy", label = "Buying " .. CW.ItemName(id), sub = "To sell to a vendor. Waiting for the auction house", icon = CW.ItemIcon(id) }
  end
  local runA = not S.flipReady and CW.FlipRunAction()
  if runA then return runA end
  local fr = S.flipReady
  if fr and S.ctx.ah then
    local n, pay, worth, _, part = CW.FlipOffer(fr)
    if n and n > 0 then
      local all = fr.live and fr.live.kind == "commodity" and part and fr.live.n
      return { kind = "confirm", label = "Buy " .. n .. (all and (" of " .. all) or "") .. " " .. CW.ItemName(fr.id) .. " for " .. CW.Money(pay),
               sub = part and ("What your gold buys. A vendor pays " .. CW.Money(worth) .. ": +" .. CW.Money(worth - pay))
                 or ("A vendor pays " .. CW.Money(worth) .. ": +" .. CW.Money(worth - pay) .. ". Click to buy."),
               icon = CW.ItemIcon(fr.id), run = function() CW.FlipDo(fr) end }
    end
  end

  if S.route then
    local r = S.route
    local d = CW.RouteVector()
    if d and d < 6 then
      local what = r.object and ("Right here: right-click the " .. r.name:lower()) or ("Right here: right-click " .. r.name)
      return { kind = "busy", label = what, sub = (r.why and (r.why .. "  ·  ") or "") .. "click to stop", icon = BAG,
               run = function() CW.EndRoute(true) end }
    end
    return { kind = "busy", label = "Going to " .. r.name, sub = (CW.DistanceText(d) or CW.MapName(r.uiMap))
             .. (r.why and ("  ·  " .. r.why) or (r.sub and ("  ·  " .. r.sub) or "")) .. "  ·  click to stop", icon = BAG,
             run = function() CW.EndRoute(true) end }
  end

  -- At the auction house: the list of everything to do there (crafts to list first), in order.
  if S.ctx.ah and S.refresh and not S.refresh.preview and not S.refresh.money and S.plan then
    local rf = S.refresh
    return { kind = "busy", label = "Checking prices " .. math.min(rf.done + 1, rf.total) .. " of " .. rf.total,
             sub = "Then everything to do here, in one list", icon = COIN,
             progress = rf.total > 0 and rf.done / rf.total or 0 }
  end
  if S.ctx.ah and not (S.refresh and not S.refresh.money) then
    local la = CW.AHAction() or (not S.ahList and CW.ListAction())
    if la then return la end
  end

  local p = S.prof
  if S.err == "noprof" or not p then return Info("No profession found", "Learn one, then open its window once", BOOK) end
  if S.err == "unread" then
    return { kind = "primary", label = "Open " .. p.skill, sub = "So Craftwright can read your recipes", icon = p.icon,
             run = function() CW.OpenProfession(p.skill) end }
  end
  if S.err == "plan" then return Info("Couldn't work out a plan", "Type /cw log and send the text", BOOK) end
  local plan = S.plan
  if not plan then return Info("Working out a plan", "One moment", p.icon) end
  if plan.idle then
    return { kind = "info", label = "Nothing planned", sub = "Click to level " .. p.skill .. " again", icon = p.icon,
             run = function() CW.SetIdle(false, "Leveling " .. p.skill .. " again.") end, key = false, quiet = true }
  end
  -- At the mailbox: take out what the route needs first.
  if S.ctx.mail then
    local wants = CW.MailWants()
    if #wants > 0 then
      local tip = {}
      for _, w in ipairs(wants) do tip[#tip + 1] = { CW.ItemName(w.id), tostring(w.n) } end
      local one = #wants == 1 and wants[1]
      return { kind = "primary", icon = one and CW.ItemIcon(one.id) or BAG,
               label = one and ("Take " .. (one.n > 1 and (one.n .. " ") or "") .. CW.ItemName(one.id)) or ("Take " .. #wants .. " things from the mail"),
               sub = "From your mailbox: what the route needs", run = function() CW.TakeFromMail(wants) end,
               tipTitle = "From your mailbox", tip = tip }
    end
  end
  local st = plan.steps[1]
  if not st then
    local la = CW.ListTrip("the route is done")
    if la then return la end
    if S.rank >= math.min(S.target, S.max) and S.target > S.max then
      local rankName = CW.RANKS[S.max] or "the next rank"
      if S.trainedRank and GetTime() - S.trainedRank < 5 then
        return { kind = "busy", label = "Trained " .. rankName .. " " .. p.skill, sub = "Updating your skill cap", icon = p.icon }
      end
      if CW.TrainerLoading() then return { kind = "busy", label = "Reading the trainer's list", sub = "One moment", icon = p.icon } end
      if S.ctx.trainer then
        local ri, rcost = CW.RankService()
        local li, lkind = CW.RankListed()
        CW.NoteTrainer(S.atTrainer, CW.TierFor(S.max), li ~= nil)
        if not ri and lkind == "unavailable" then
          local lvl = GetTrainerServiceLevelReq and GetTrainerServiceLevelReq(li)
          return Info(rankName .. " " .. p.skill .. " needs a higher level",
            lvl and lvl > 0 and ("This trainer teaches it from level " .. lvl) or "This trainer teaches it once you're higher level", p.icon)
        end
        if ri then
          return { kind = "primary", label = "Train " .. rankName .. " " .. p.skill, sub = "Costs " .. CW.Money(rcost), icon = p.icon,
                   run = function()
                     BuyTrainerService(ri)
                     S.trainedRank = GetTime()
                     CW.Msg("Trained " .. rankName .. ".", "good")
                     C_Timer.After(1, CW.Replan)
                   end }
        end
        S.tried = S.tried or {}
        if S.atTrainer then S.tried[S.atTrainer] = true end
        local tr = CW.Trainer(p.skill, CW.TierFor(S.max))
        if tr then return GoAction(tr, "trainer", "teaches " .. rankName, p.icon, "Try " .. tr.name .. " instead") end
        return Info("This trainer can't train " .. rankName, "Try another " .. p.skill .. " trainer", p.icon)
      end
      local tr = CW.Trainer(p.skill, CW.TierFor(S.max))
      if tr then return GoAction(tr, "trainer", "to train " .. rankName, p.icon) end
      return Info("At your skill cap (" .. S.max .. ")", "Train " .. rankName .. " at a " .. p.skill .. " trainer", p.icon)
    end
    if S.rank >= S.target then
      if S.max > S.rank then
        return { kind = "primary", label = "Target reached: " .. S.rank, sub = "Click to aim for " .. S.max, icon = p.icon,
                 run = function() CW.SetTarget(S.max) end }
      end
      -- at your target and your cap: nowhere to go. Going on takes the next rank, which you ask for by aiming higher.
      local rankName = CW.RANKS[S.max]
      if rankName and S.max < 300 then
        return { kind = "primary", label = "Target reached: " .. S.rank, icon = p.icon,
                 sub = "Click to aim for " .. (S.max + 75) .. " (train " .. rankName .. " first)",
                 run = function() CW.SetTarget(S.max + 75) end }
      end
      return Info("Target reached: " .. S.rank, "The most there is to learn", p.icon)
    end
    return Info("No recipe gives skill here", "Try allowing recipes to learn, or bring back skipped ones", p.icon)
  end

  local c = CW.Current()
  S.cur = c
  if not c then return Info("Recipe data missing", "Type /cw log and send the text", BOOK) end
  local name = CW.RecipeName(st.spell)

  -- At a trainer: learn everything the route needs from it, in one press.
  if S.ctx.trainer then
    local list, cost, later = CW.TrainerLearnable()
    if #list > 0 then
      local tip = {}
      for _, e in ipairs(list) do tip[#tip + 1] = { CW.RecipeName(e.spell), e.cost > 0 and CW.Money(e.cost) or "free" } end
      local sub = (cost > 0 and ("Costs " .. CW.Money(cost)) or "Free") .. ". Everything the route needs from here."
      if later > 0 then sub = (cost > 0 and ("Costs " .. CW.Money(cost)) or "Free") .. ". " .. later .. " more once your skill is higher." end
      return { kind = "primary", label = #list == 1 and ("Learn " .. CW.RecipeName(list[1].spell)) or ("Learn " .. #list .. " recipes"),
               sub = sub, icon = #list == 1 and CW.RecipeIcon(list[1].spell) or BOOK, run = CW.LearnAll,
               tipTitle = "Recipes to learn here", tip = tip }
    end
  end

  -- Learn it first (the recipe, or the recipe for a material it makes).
  local learns = CW.StepLearns(st)
  if learns[1] then
    local src = learns[1].src
    name = CW.RecipeName(learns[1].spell)
    local lspell = learns[1].spell
    if src.kind == "item" and src.item then
      local item, iname = src.item, CW.ItemName(src.item)
      if CW.Count(src.item) > 0 then
        -- using an item takes a secure button: the big button becomes one for this (UI.lua)
        return { kind = "primary", label = "Learn " .. name, sub = "Uses " .. iname .. " from your bags", icon = CW.ItemIcon(item),
                 useItem = item, key = false }
      end
      local _, _, mailed = CW.Held(item)
      if mailed > 0 then
        if S.ctx.mail then
          return Info(iname .. " isn't here yet", "Mail can take a moment. It shows up here when it comes", CW.ItemIcon(item))
        end
        local mb = CW.Mailbox()
        if mb then return GoAction(mb, "mail", "pick up " .. iname, CW.ItemIcon(item), "Go to a mailbox") end
        return Info("From your mailbox: " .. iname, "You bought it. Then right-click it to learn it", CW.ItemIcon(item))
      end
      local mi, each = MerchantIndex(item)
      if mi then
        return { kind = "primary", label = "Buy " .. iname, sub = "From this vendor for " .. CW.Money(each), icon = CW.ItemIcon(item),
                 run = function() CW.BuyFromMerchant(item, 1) end }
      end
      if S.ctx.ah then
        return { kind = "primary", label = "Find " .. iname, sub = "On the auction house" .. (src.price and (", about " .. CW.Money(src.price)) or ""),
                 icon = CW.ItemIcon(item), run = function() CW.FindRecipe(item) end }
      end
      if src.from ~= "vendor" then
        local ah = CW.Auctioneer()
        if ah then return GoAction(ah, "ah", "buy " .. iname, CW.ItemIcon(item), "Go to the auction house") end
      else
        local v = CW.Vendors({ item })[1]
        if v then return GoAction(v, "vendor", "sells " .. iname, CW.ItemIcon(item)) end
      end
      return Info("Get " .. iname, ((src.from == "vendor") and "Sold by a vendor" or "On the auction house")
        .. (src.price and (", about " .. CW.Money(src.price)) or "") .. ". Or skip it.", CW.ItemIcon(item))
    end
    if CW.TrainerLoading() then return { kind = "busy", label = "Reading the trainer's list", sub = "One moment", icon = CW.RecipeIcon(lspell) } end
    if S.ctx.trainer then
      local i, cost, kind = CW.TrainerService(lspell)
      if kind == "used" then
        -- the trainer says it's learned; the recipe list hasn't caught up yet
        C_Timer.After(0, function() Learned(lspell) end)
        return { kind = "busy", label = "Learned " .. name, sub = "Updating the plan", icon = CW.RecipeIcon(lspell) }
      end
      if kind == "unavailable" then
        return Info("Learn " .. name .. " later", "This trainer teaches it once your skill is higher", CW.RecipeIcon(lspell))
      end
      -- this one can't: the next nearest that can
      if S.atTrainer then S.tried = S.tried or {} S.tried[S.atTrainer] = true end
      local tr = CW.TrainerFor(lspell)
      if tr then return GoAction(tr, "trainer", "teaches " .. name, CW.RecipeIcon(lspell), "Try " .. tr.name .. " instead") end
      return Info("This trainer can't teach " .. name, "Try another " .. p.skill .. " trainer, or skip it", CW.RecipeIcon(lspell))
    end
    local tr = CW.TrainerFor(lspell)
    local fee = src.price and src.price > 0 and (", " .. CW.Money(src.price)) or ""
    if tr then return GoAction(tr, "trainer", "to learn " .. name .. fee, CW.RecipeIcon(lspell)) end
    return Info("Learn " .. name, "Visit a " .. p.skill .. " trainer, or skip it", CW.RecipeIcon(lspell))
  end
  name = CW.RecipeName(st.spell)

  -- Bags full.
  if c.room <= 0 then
    if S.ctx.merchant and DB.sellCrafts and DB.resale ~= "keep" then
      local s = CW.Sellable()
      if s.count > 0 then
        return { kind = "primary", label = "Sell " .. s.count .. " crafted items", sub = "For " .. CW.Money(s.value)
                 .. (s.kept > 0 and (". Keeping " .. s.kept .. " to list on the AH.") or ""), icon = COIN, run = CW.SellNow }
      end
    end
    local la = CW.ListTrip("bags are full")
    if la then return la end
    return Info("Bags are full", "Sell or bank something, then press again", BAG)
  end

  -- At the bank: take out what you already own instead of buying it.
  if S.ctx.bank then
    local wants, tip = {}, {}
    for _, b in ipairs(c.bank) do
      if b.where == "bank" then
        wants[#wants + 1] = { id = b.id, n = b.n }
        tip[#tip + 1] = { CW.ItemName(b.id), tostring(b.n) }
      end
    end
    if #wants > 0 then
      return { kind = "primary", icon = #wants == 1 and CW.ItemIcon(wants[1].id) or BAG,
               label = #wants == 1 and ("Take " .. wants[1].n .. " " .. CW.ItemName(wants[1].id)) or ("Take " .. #wants .. " materials"),
               sub = "From your bank, so you don't buy them", run = function() CW.TakeFromBank(wants) end,
               tipTitle = "From your bank", tip = tip }
    end
  end

  -- Buy what's short, where you are.
  for _, b in ipairs(c.buys) do
    local mi, each = MerchantIndex(b.id)
    if mi then
      return { kind = "primary", label = "Buy " .. b.n .. " " .. CW.ItemName(b.id),
               sub = "From this vendor for " .. CW.Money(each * b.n) .. ((b.spare or 0) > 0 and (", " .. b.spare .. " of them spare") or ""),
               icon = CW.ItemIcon(b.id), run = function() CW.BuyFromMerchant(b.id, b.n) end }
    end
  end
  if S.ctx.ah and not S.ahList then
    local list = CW.ShoppingList(c)
    if #list > 0 then
      local b = list[1]
      local sum = 0
      for _, x in ipairs(list) do sum = sum + (x.cost or 0) end
      if S.shop then S.shop.total = S.shop.done + #list end
      local what = b.n .. " " .. CW.ItemName(b.id)
      local sub
      if #list == 1 then
        sub = b.cost and ("About " .. CW.Money(b.cost) .. " (" .. CW.Money(b.cost / b.n) .. " each)") or "The price shows before you pay"
        if b.few then sub = "Only " .. b.n .. " listed. " .. sub
        elseif b.ahead then sub = sub .. ". For the next steps"
        elseif (b.spare or 0) > 0 then sub = sub .. ". " .. b.spare .. " spare" end
      else
        sub = "Next: " .. what .. (b.ahead and " (next steps)" or "") .. ". About " .. CW.Money(sum) .. " in all, a click each"
      end
      return { kind = "primary", label = ShopLabel() or (#list > 1 and ("Buy all " .. #list .. " items") or ("Buy " .. what)),
               sub = sub, icon = CW.ItemIcon(b.id), run = function() CW.BuyNext(b, #list) end }
    end
    S.shop = nil
  end

  -- At a vendor with crafts to sell: sell them.
  if S.ctx.merchant and DB.sellCrafts and DB.resale ~= "keep" then
    local s = CW.Sellable()
    if s.count > 0 then
      return { kind = "primary", label = "Sell " .. s.count .. " crafted items", sub = "For " .. CW.Money(s.value)
               .. (s.kept > 0 and (". Keeping " .. s.kept .. " to list on the AH.") or ""), icon = COIN, run = CW.SellNow }
    end
  end

  -- A material you craft yourself.
  for _, sc in ipairs(c.subs) do
    local n = math.min(sc.n, sc.canMake)
    if n > 0 then
      local mr = K.Known.Recipe(sc.spell)
      local counts = not (mr and mr.grey and S.rank and S.rank >= mr.grey)
      return CraftAction(sc.spell, n, (counts and "Counts for skill too. " or "") .. "Used by " .. name, true)
    end
  end

  -- Craft.
  if c.batch > 0 then
    local sub = "Skill " .. st.from .. " to " .. st.to
    if st.job then
      local j = CW.Job()
      sub = j and ("To sell: " .. (j.done or 0) .. " of " .. j.n .. " made") or "To sell"
    end
    if c.batch < c.need then
      if c.room < c.need and c.room <= c.canMake then sub = "Bags hold " .. c.batch .. " of " .. c.need .. ". Sell, then press again."
      else sub = "Materials for " .. c.batch .. " of " .. c.need .. ". Buy the rest later." end
    end
    return CraftAction(st.spell, c.batch, sub)
  end

  -- Nothing to craft with yet.
  local bt = c.bank[1]
  if bt then
    local what = bt.n .. " " .. CW.ItemName(bt.id)
    if bt.where == "mail" and not S.ctx.mail then
      local mb = CW.Mailbox()
      if mb then return GoAction(mb, "mail", "pick up " .. what, CW.ItemIcon(bt.id), "Go to a mailbox") end
    elseif bt.where == "bank" and not S.ctx.bank then
      local bk = CW.Banker()
      if bk then return GoAction(bk, "bank", "take out " .. what, CW.ItemIcon(bt.id), "Go to the bank") end
    end
    if bt.where == "mail" and S.ctx.mail then
      return Info(CW.ItemName(bt.id) .. " isn't here yet", "Mail can take a moment. It shows up here when it comes", CW.ItemIcon(bt.id))
    end
    return Info("From your " .. (bt.where == "mail" and "mailbox" or "bank") .. ": " .. what,
      "You have them, so no need to buy", CW.ItemIcon(bt.id))
  end
  -- a vendor has what's missing: go there, unless the auction house is needed too and it's nearer
  local fromVendor = {}
  for _, x in ipairs(c.buys) do if x.kind == "vendor" then fromVendor[#fromVendor + 1] = x.id end end
  if #fromVendor > 0 then
    local v = CW.Vendors(fromVendor)[1]
    local ahBuy
    for _, x in ipairs(c.buys) do if x.kind ~= "vendor" then ahBuy = ahBuy or x end end
    local ah = (ahBuy or CW.ToListCount() > 0) and CW.Auctioneer()
    if v and ah and ah.dist and v.dist and ah.dist < v.dist then
      local why = ahBuy and ("buy " .. ahBuy.n .. " " .. CW.ItemName(ahBuy.id)) or "list your crafts"
      return GoAction(ah, "ah", why .. ", then " .. v.name, ahBuy and CW.ItemIcon(ahBuy.id) or BAG, "Go to the auction house")
    end
    if v then
      local names = {}
      for _, id in ipairs(v.sells) do names[#names + 1] = CW.ItemName(id) end
      return { kind = "primary", label = "Go to " .. v.name,
               sub = (CW.DistanceText(v.dist) or CW.MapName(v.uiMap)) .. ". Sells " .. table.concat(names, ", "),
               icon = CW.ItemIcon(v.sells[1]), run = function() S.autoOff = nil CW.GoTo(v) end, go = { place = v, kind = "vendor" },
               tipTitle = v.name .. (v.sub and (" <" .. v.sub .. ">") or ""),
               tip = (function() local t = {} for _, id in ipairs(v.sells) do t[#t + 1] = { CW.ItemName(id), "sells it" } end return t end)() }
    end
  end
  local b = c.buys[1]
  if b then
    if b.kind == "vendor" then return Info("Buy " .. b.n .. " " .. CW.ItemName(b.id), "A trade goods vendor sells it", CW.ItemIcon(b.id)) end
    local ah = CW.Auctioneer()
    if ah then return GoAction(ah, "ah", "buy " .. b.n .. " " .. CW.ItemName(b.id), CW.ItemIcon(b.id), "Go to the auction house") end
    return Info("Buy " .. b.n .. " " .. CW.ItemName(b.id), "Open the auction house, then press again", CW.ItemIcon(b.id))
  end
  return Info("Can't craft " .. name .. " yet", "Check its materials", CW.RecipeIcon(st.spell))
end

---------------------------------------------------------------------------------------------------------------------
-- Finding vendors: Questie's database says who sells an item and where they stand; HereBeDragons (in Questie) says
-- how far that is.

local function Questie()
  local QL = rawget(_G, "QuestieLoader")
  if not QL then return nil end
  local db = QL:ImportModule("QuestieDB")
  if not (db and db.QueryItemSingle and db.QueryNPCSingle) then return nil end
  return db, QL:ImportModule("ZoneDB"), QL:ImportModule("QuestieMap")
end

local function HBD() return LibStub and LibStub("HereBeDragons-2.0", true) end

-- The spawn of a Questie NPC or object nearest you: { uiMap, x, y (0-1), dist (yards, your continent only) }.
local function Locate(spawns, zone, hbd, px, py, pinst)
  local best
  for area, list in pairs(type(spawns) == "table" and spawns or {}) do
    local uiMap = zone and zone.GetUiMapIdByAreaId and zone:GetUiMapIdByAreaId(area)
    for _, c in ipairs(type(list) == "table" and list or {}) do
      if uiMap and c[1] and c[2] and c[1] >= 0 then
        local x, y = c[1] / 100, c[2] / 100
        local d
        if hbd and px then
          local wx, wy, inst = hbd:GetWorldCoordinatesFromZone(x, y, uiMap)
          if wx and inst == pinst then d = hbd:GetWorldDistance(inst, px, py, wx, wy) end
        end
        if not best or (d and (not best.dist or d < best.dist)) then best = { uiMap = uiMap, x = x, y = y, dist = d } end
      end
    end
  end
  return best
end

-- Places from a list of Questie NPC or object ids, nearest first, friendly NPCs only, optionally filtered:
-- { { id, npc | object, name, sub, uiMap, x, y, dist } }. Kept 3 seconds per key.
local placeCache = {}
function CW.Places(key, ids, isObject, filter)
  local c = placeCache[key]
  if c and GetTime() - c.t < 3 then return c.list end
  local list = {}
  local db, zone = Questie()
  if db and ids then
    local hbd = HBD()
    local px, py, pinst
    if hbd then px, py, pinst = hbd:GetPlayerWorldPosition() end
    local Q = isObject and db.QueryObjectSingle or db.QueryNPCSingle
    for _, id in ipairs(ids) do
      local okS, spawns = pcall(Q, id, "spawns")
      if okS and type(spawns) == "table" then
        local friendly = true
        if not isObject then
          local ok, fac = pcall(Q, id, "friendlyToFaction")
          friendly = ok and (not db.IsFriendlyToPlayer or db.IsFriendlyToPlayer(fac))
        end
        if friendly then
          local _, name = pcall(Q, id, "name")
          local sub
          if not isObject then
            local _, s2 = pcall(Q, id, "subName")
            sub = type(s2) == "string" and s2 ~= "" and s2 or nil
          end
          local e = { id = id, npc = not isObject and id or nil, object = isObject and id or nil,
                      name = type(name) == "string" and name or tostring(id), sub = sub }
          if not filter or filter(e) then
            local loc = Locate(spawns, zone, hbd, px, py, pinst)
            if loc then
              e.uiMap, e.x, e.y, e.dist = loc.uiMap, loc.x, loc.y, loc.dist
              list[#list + 1] = e
            end
          end
        end
      end
    end
    table.sort(list, function(a, b)
      if (a.dist ~= nil) ~= (b.dist ~= nil) then return a.dist ~= nil end
      if a.dist and b.dist and a.dist ~= b.dist then return a.dist < b.dist end
      return a.id < b.id
    end)
  end
  placeCache[key] = { t = GetTime(), list = list }
  return list
end

local function Townsfolk()
  local QL = rawget(_G, "QuestieLoader")
  local t = QL and QL:ImportModule("Townsfolk")
  return t
end

function CW.Auctioneer()
  local t = Townsfolk()
  return CW.Places("ah", t and t.townsfolk and t.townsfolk["Auctioneer"], false)[1]
end

function CW.Banker()
  local t = Townsfolk()
  return CW.Places("bank", t and t.townsfolk and t.townsfolk["Banker"], false)[1]
end

function CW.Mailbox()
  local t = Townsfolk()
  local fac = UnitFactionGroup and UnitFactionGroup("player")
  local ids = t and t.factionSpecificTownsfolk and t.factionSpecificTownsfolk[fac] and t.factionSpecificTownsfolk[fac]["Mailbox"]
  if not ids and t and t.GetMailboxes then ids = t.GetMailboxes() end
  local m = CW.Places("mail", ids, true)[1]
  if m then m.name = "Mailbox" end
  return m
end

-- "anvil" or "forge": Questie's profession stations.
function CW.Station(kind)
  local QL = rawget(_G, "QuestieLoader")
  local ps = QL and QL:ImportModule("ProfessionStations")
  local st = CW.Places("station:" .. kind, ps and ps.data and ps.data[kind], true)[1]
  if st then st.name = kind == "forge" and "Forge" or "Anvil" end
  return st
end

-- How far a trainer trains: 1 Apprentice, 2 Journeyman, 3 Expert, 4 Artisan. What a visit showed, first (kept
-- account-wide: CraftwrightDB.trainerTier); else its title, which names the trainer's own rank, one above the highest
-- it teaches: a "Journeyman Alchemist" teaches Apprentice, an "Expert Alchemist" (Bena Winterhoof, Yelmak) up to
-- Journeyman, an "Artisan Alchemist" up to Expert, a "Master" up to Artisan. A title that doesn't say (a city's
-- "Tailoring Trainer"), up to Expert.
local function TrainerTier(sub)
  sub = (sub or ""):lower()
  if sub:find("master") or sub:find("grand") then return 4 end
  if sub:find("artisan") then return 3 end
  if sub:find("expert") then return 2 end
  if sub:find("journeyman") or sub:find("apprentice") then return 1 end
  return 3
end
CW.TrainerTier = TrainerTier

function CW.TrainerTierOf(e)
  local known = DB and DB.trainerTier and e and DB.trainerTier[e.id]
  if known then return known end
  return TrainerTier(e and e.sub)
end

-- A visit settled it: this trainer trains `tier` (can = true) or not (can = false: it stops below it).
function CW.NoteTrainer(npc, tier, can)
  if not (DB and npc and tier) then return end
  DB.trainerTier = DB.trainerTier or {}
  local old = DB.trainerTier[npc]
  local new = can and math.max(old or tier, tier) or math.min(old or 4, tier - 1)
  if new ~= old then
    DB.trainerTier[npc] = new
    CW.Log("trainer %s trains up to tier %d", tostring(npc), new)
  end
end
local function TierFor(rank)
  if rank < 75 then return 1 elseif rank < 150 then return 2 elseif rank < 225 then return 3 end
  return 4
end
CW.TierFor = TierFor
CW.RANKS = { [75] = "Journeyman", [150] = "Expert", [225] = "Artisan", [300] = "Master" }

-- The nearest trainer of your profession who teaches up to `tier`, and that you haven't found can't help (nor, with
-- `spell`, whose list you've seen without it).
function CW.Trainer(skill, tier, spell)
  local t = Townsfolk()
  local line = HP.Who and HP.Who.SkillLine and HP.Who.SkillLine(skill)
  local ids = t and t.professionTrainers and line and t.professionTrainers[line]
  S.tried = S.tried or {}
  local triedKey = {}
  for id in pairs(S.tried) do triedKey[#triedKey + 1] = id end
  table.sort(triedKey)
  local at = spell and (K.Level.LearnAt(spell) or 0) or 0
  return CW.Places("trainer:" .. skill .. ":" .. tier .. ":" .. tostring(spell) .. ":" .. table.concat(triedKey, ","), ids, false, function(e)
    if CW.TrainerTierOf(e) < tier or S.tried[e.id] then return false end
    local seen = spell and DB.trainerLists and DB.trainerLists[e.id] and DB.trainerLists[e.id][skill]
    if seen and not seen.spells[spell] and (seen.top or 0) >= at then return false end
    return true
  end)[1]
end

-- Where to learn a trainer's recipe: who's known to teach it (the special ones, or a trainer whose list had it),
-- nearest first; else the nearest trainer of your profession that could.
function CW.TrainerFor(spell)
  local who = CW.SpecialTrainers(spell) or CW.ListedBy(spell)
  if who and who[1] then
    local ids = {}
    for _, id in ipairs(who) do if not (S.tried and S.tried[id]) then ids[#ids + 1] = id end end
    local p = CW.Places("teaches:" .. spell .. ":" .. table.concat(ids, ","), ids, false)[1]
    if p then return p end
  end
  local at = K.Level.LearnAt(spell) or S.rank or 1
  return CW.Trainer(S.prof.skill, TierFor(at), spell)
end

-- Friendly vendors that sell any of `ids`, best first (sells the most of them, then nearest):
-- { { npc, name, sub, sells = { id }, uiMap, x, y (0-1), dist (yards, same continent only) } }.
function CW.Vendors(ids)
  local db, zone = Questie()
  if not db then return {} end
  local hbd = HBD()
  local px, py, pinst
  if hbd then px, py, pinst = hbd:GetPlayerWorldPosition() end
  local by, out = {}, {}
  for _, id in ipairs(ids) do
    local ok, vendors = pcall(db.QueryItemSingle, id, "vendors")
    for _, npc in ipairs(ok and type(vendors) == "table" and vendors or {}) do
      local okF, fac = pcall(db.QueryNPCSingle, npc, "friendlyToFaction")
      if okF and (not db.IsFriendlyToPlayer or db.IsFriendlyToPlayer(fac)) then
        local v = by[npc]
        if not v then
          local _, name = pcall(db.QueryNPCSingle, npc, "name")
          local _, sub = pcall(db.QueryNPCSingle, npc, "subName")
          local _, spawns = pcall(db.QueryNPCSingle, npc, "spawns")
          v = { id = npc, npc = npc, name = type(name) == "string" and name or ("NPC " .. npc), sub = type(sub) == "string" and sub or nil, sells = {} }
          local loc = Locate(spawns, zone, hbd, px, py, pinst)
          if loc then v.uiMap, v.x, v.y, v.dist = loc.uiMap, loc.x, loc.y, loc.dist end
          by[npc] = v
          if v.uiMap then out[#out + 1] = v end
        end
        v.sells[#v.sells + 1] = id
      end
    end
  end
  table.sort(out, function(a, b)
    if #a.sells ~= #b.sells then return #a.sells > #b.sells end
    if (a.dist ~= nil) ~= (b.dist ~= nil) then return a.dist ~= nil end
    if a.dist and b.dist and a.dist ~= b.dist then return a.dist < b.dist end
    return a.npc < b.npc
  end)
  return out
end

-- The nearest friendly vendor on your continent that sells `id` (Questie), or nil.
function CW.NearVendor(id)
  for _, v in ipairs(CW.Vendors({ id })) do
    if v.dist then return v end
  end
end

-- Whether Questie knows vendors for an item and none of them sells to you (the other faction's).
function CW.OnlyUnfriendlyVendors(id)
  local db = Questie()
  if not db then return false end
  local ok, vendors = pcall(db.QueryItemSingle, id, "vendors")
  if not (ok and type(vendors) == "table" and #vendors > 0) then return false end
  return #CW.Vendors({ id }) == 0
end

function CW.MapName(uiMap)
  local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(uiMap)
  return info and info.name or "another zone"
end

local PlatesOn, PlatesOff   -- below, with the marker over the vendor's head

-- Where you're headed: the game's map waypoint (and its on-screen marker) where the client has them, Questie's map
-- icons for the vendor, and Craftwright's arrow.
-- kind: what ends the route: "vendor" (a merchant opens), "trainer", "ah", "bank", "mail" (those windows open), or
-- "station" (you're within a few yards).
function CW.GoTo(v, kind)
  if not v then return end
  CW.EndRoute()
  S.route = { kind = kind or "vendor", npc = v.npc, object = v.object, name = v.name, sub = v.sub, uiMap = v.uiMap, x = v.x, y = v.y,
              sells = v.sells, why = v.why }
  local ok = pcall(function()
    if C_Map and C_Map.CanSetUserWaypointOnMap and C_Map.CanSetUserWaypointOnMap(v.uiMap) and UiMapPoint then
      C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(v.uiMap, v.x, v.y))
      if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then C_SuperTrack.SetSuperTrackedUserWaypoint(true) end
      S.route.waypoint = true
    end
  end)
  local _, _, map = Questie()
  local title = v.name .. (v.sub and (" <" .. v.sub .. ">") or "") .. " (Craftwright)"
  if map and v.npc and map.ShowNPC then
    S.route.marked = pcall(map.ShowNPC, map, v.npc, nil, nil, title, nil, nil, "Craftwright")
  elseif map and v.object and map.ShowObject then
    S.route.marked = pcall(map.ShowObject, map, v.object, nil, nil, title, nil, nil, "Craftwright")
  end
  if v.npc then PlatesOn(S.route) end
  CW.Log("route (%s) to %s (%s %s) map %s %.1f,%.1f waypoint=%s marked=%s", S.route.kind, v.name, v.npc and "npc" or "object",
    tostring(v.npc or v.object), tostring(v.uiMap), v.x * 100, v.y * 100, tostring(S.route.waypoint), tostring(S.route.marked))
  if CW.UI.ShowArrow then CW.UI.ShowArrow() end
  CW.Changed()
end

-- A marker over the NPC's head. Addons can only reach an NPC through a unit (a nameplate here), so friendly NPC
-- nameplates go on while you walk there; when theirs shows up it gets Craftwright's arrow. Your nameplate settings
-- go back when the route ends. (No raid marker: this client only lets SetRaidTarget run from a click.)
local PLATE_CVARS = { "nameplateShowFriends", "nameplateShowFriendlyNPCs" }

local function NpcOf(unit)
  local guid = UnitGUID and UnitGUID(unit)
  if not guid then return nil end
  local kind, _, _, _, _, id = strsplit("-", guid)
  if kind == "Creature" then return tonumber(id) end
end

-- Something the route needs from a trainer of your profession: "recipe" (a recipe it teaches), "rank" (you're at
-- your cap and the target is above it), or nil.
function CW.WantsTrainer()
  if not (S.prof and S.rank and S.max and S.target) then return nil end
  if S.rank >= S.max and S.target > S.max and CW.RANKS[S.max] then return "rank" end
  for _, st in ipairs(S.plan and S.plan.steps or {}) do
    for _, l in ipairs(CW.StepLearns(st)) do
      if l.src and l.src.kind ~= "item" then return "recipe" end
    end
  end
end

-- Whether this NPC trains your profession: Questie's list of its trainers, the trainer the route is going to, or a
-- title like "Tailoring Trainer" / "Expert Tailor".
function CW.IsOurTrainer(npc)
  if not (npc and S.prof) then return false end
  if S.route and S.route.kind == "trainer" and S.route.npc == npc then return true end
  -- one whose list you've seen, or one of the special ones (CW.SPECIAL_TRAINERS)
  if DB.trainerLists and DB.trainerLists[npc] and DB.trainerLists[npc][S.prof.skill] then return true end
  for spell in pairs(CW.SPECIAL_TRAINERS) do
    for _, id in ipairs(CW.SpecialTrainers(spell) or {}) do if id == npc then return true end end
  end
  local t = Townsfolk()
  local line = HP.Who and HP.Who.SkillLine and HP.Who.SkillLine(S.prof.skill)
  local ids = t and t.professionTrainers and line and t.professionTrainers[line]
  for _, id in ipairs(type(ids) == "table" and ids or {}) do
    if id == npc then return true end
  end
  local db = Questie()
  if db then
    local ok, sub = pcall(db.QueryNPCSingle, npc, "subName")
    local stem = S.prof.skill:lower():gsub("ing$", "")
    if ok and type(sub) == "string" and sub:lower():find(stem, 1, true) and sub:lower():find("train", 1, true) then return true end
  end
  return false
end

-- The chat option that opens the trainer's list: by type ("trainer"), by its icon, or by its words ("Train me.").
-- Returns a function that picks it, and its text.
local TRAINER_ICON = 132058
function CW.TrainOption()
  local G = C_GossipInfo
  if G and G.GetOptions then
    local opts = G.GetOptions() or {}
    local pick
    for i, o in ipairs(opts) do
      if o.type == "trainer" or o.icon == TRAINER_ICON or o.overrideIconID == TRAINER_ICON then pick = pick or { i, o } end
    end
    if not pick then
      for i, o in ipairs(opts) do
        local t = (o.name or ""):lower()
        if t:find("train", 1, true) and not (t:find("unlearn", 1, true) or t:find("forget", 1, true) or t:find("reset", 1, true)) then
          pick = pick or { i, o }
        end
      end
    end
    if not pick then return nil end
    local i, o = pick[1], pick[2]
    return function()
      if o.gossipOptionID and G.SelectOption then G.SelectOption(o.gossipOptionID, "", true)
      elseif G.SelectOptionByIndex then G.SelectOptionByIndex(o.orderIndex or i, "", true)
      elseif SelectGossipOption then SelectGossipOption(i) end
    end, o.name
  elseif GetGossipOptions and SelectGossipOption then
    local t = { GetGossipOptions() }
    for i = 2, #t, 2 do
      if t[i] == "trainer" then
        local n = i / 2
        return function() SelectGossipOption(n) end, t[i - 1]
      end
    end
  end
end

-- Talking to a trainer of your profession when the route needs something from one: picks "Train me" for you, so the
-- list opens and Craftwright learns from it. Hold Shift while you right-click to get the chat instead. A trainer
-- offering you a quest keeps its chat window.
function CW.TrainerGossip()
  if not (DB.autoLearn and S.prof and CW.UI.Shown()) then return end
  if IsShiftKeyDown and IsShiftKeyDown() then return end
  local npc = NpcOf("npc")
  if not CW.IsOurTrainer(npc) then return end
  local why = CW.WantsTrainer()
  if not why then CW.Log("trainer chat: npc %s, route needs nothing from a trainer", tostring(npc)) return end
  local G = C_GossipInfo
  local quests = (G and G.GetNumAvailableQuests and G.GetNumAvailableQuests()) or (GetNumGossipAvailableQuests and GetNumGossipAvailableQuests()) or 0
  if quests > 0 then CW.Log("trainer chat: npc %s offers a quest, left open", tostring(npc)) return end
  local pick, text = CW.TrainOption()
  if not pick then CW.Log("trainer chat: npc %s, no train option found", tostring(npc)) return end
  CW.Log("trainer chat: npc %s, picked \"%s\" (%s)", tostring(npc), tostring(text), why)
  pick()
end

function CW.PlateAdded(unit)
  local r = S.route
  if not r or NpcOf(unit) ~= r.npc then return end
  r.unit = unit
  local plate = C_NamePlate and C_NamePlate.GetNamePlateForUnit and C_NamePlate.GetNamePlateForUnit(unit)
  if plate and CW.UI.MarkPlate then CW.UI.MarkPlate(plate, r.name) end
  CW.Log("marked %s over its head (%s)", r.name, unit)
end

function CW.PlateRemoved(unit)
  local r = S.route
  if r and r.unit == unit then
    r.unit = nil
    if CW.UI.UnmarkPlate then CW.UI.UnmarkPlate() end
  end
end

function PlatesOn(r)
  if InCombatLockdown and InCombatLockdown() then return end
  r.cvars = {}
  for _, name in ipairs(PLATE_CVARS) do
    local ok, old = pcall(GetCVar, name)
    if ok and old ~= nil then
      r.cvars[name] = old
      if old ~= "1" then pcall(SetCVar, name, "1") end
    end
  end
  for _, plate in ipairs(C_NamePlate and C_NamePlate.GetNamePlates and C_NamePlate.GetNamePlates() or {}) do
    local unit = plate.namePlateUnitToken or (plate.UnitFrame and plate.UnitFrame.unit)
    if unit then CW.PlateAdded(unit) end
  end
end

function PlatesOff(r)
  if CW.UI.UnmarkPlate then CW.UI.UnmarkPlate() end
  if not (InCombatLockdown and InCombatLockdown()) then
    for name, old in pairs(r.cvars or {}) do pcall(SetCVar, name, old) end
  end
end

function CW.EndRoute(byHand)
  local r = S.route
  if not r then return end
  S.route = nil
  if byHand then
    S.dismissed = S.dismissed or {}
    S.dismissed[r.kind .. ":" .. tostring(r.npc or r.object)] = GetTime()
    -- stopped by hand: nothing starts by itself again until you press the big button for a trip yourself
    S.autoOff = true
    CW.Log("route to %s stopped by hand: no trips on their own until one is asked for", r.name)
    if S.plan and S.plan.job then CW.Msg("Stopped. No more trips on their own until you press the button for one.", "dim")
    else S.idleAfter = true end
  end
  if r.npc then PlatesOff(r) end
  if r.waypoint and C_Map and C_Map.ClearUserWaypoint then pcall(C_Map.ClearUserWaypoint) end
  if r.marked then
    local _, _, map = Questie()
    if map and map.UnloadManualFrames then pcall(map.UnloadManualFrames, map, r.npc or r.object, "Craftwright") end
  end
  if CW.UI.HideArrow then CW.UI.HideArrow() end
  if S.idleAfter then S.idleAfter = nil CW.SetIdle(true, "Stopped. Nothing planned.") return end
  CW.Changed()
end

-- "141 yd, about 20 sec": straight-line yards (the game gives addons no walking paths) and the time at the speed
-- you're going, or running speed when you're standing.
function CW.DistanceText(d)
  if not d then return nil end
  local speed = GetUnitSpeed and GetUnitSpeed("player") or 0
  if not speed or speed < 7 then speed = 7 end
  local sec = d / speed
  local t = sec < 60 and (math.max(1, math.floor(sec + 0.5)) .. " sec") or (math.floor(sec / 60 + 0.5) .. " min")
  return math.floor(d + 0.5) .. " yd, " .. t
end

-- How far to the route's end and which way (radians from where you face, counterclockwise), when it can be told.
function CW.RouteVector()
  local r, hbd = S.route, HBD()
  if not (r and hbd) then return nil end
  local px, py, pinst = hbd:GetPlayerWorldPosition()
  local wx, wy, inst = hbd:GetWorldCoordinatesFromZone(r.x, r.y, r.uiMap)
  if not (px and wx) or inst ~= pinst then return nil end
  local angle, dist = hbd:GetWorldVector(inst, px, py, wx, wy)
  if not angle then return nil end
  local facing = GetPlayerFacing and GetPlayerFacing()
  return dist, facing and (angle - facing) or nil
end

-- A "go to" step starts by itself while Craftwright's window is open (setting): the arrow and the map point show the
-- way when it's time. Not in combat, and not a route you stopped by hand in the last 10 minutes. Closed, Craftwright
-- does nothing on its own.
function CW.AutoTravel(a)
  if not (a and a.go and DB.autoTravel and not S.route and CW.UI.Shown()) or S.autoOff then return end
  if InCombatLockdown and InCombatLockdown() then return end
  -- just after mail, the bank or a purchase, what you hold is still landing: wait for the plan to catch up
  if S.settleUntil and GetTime() < S.settleUntil then return end
  local g = a.go
  local key = g.kind .. ":" .. tostring(g.place.npc or g.place.object)
  local when = S.dismissed and S.dismissed[key]
  if when and GetTime() - when < 600 then return end
  C_Timer.After(0, function()
    if S.route or not DB.autoTravel or not CW.UI.Shown() then return end
    CW.Log("route starts by itself: %s", g.place.name)
    CW.GoTo(g.place, g.kind)
    if S.route then S.route.auto = true end
  end)
end

-- A route that started by itself and isn't wanted any more (what you needed turned up): ended.
function CW.CheckRoute()
  local r = S.route
  if not (r and r.auto) then return end
  S.route = nil
  local ok, a = pcall(CW.Action)
  S.route = r
  if not ok then return end
  local g = a and a.go
  if g and g.kind == r.kind and (g.place.npc or g.place.object) == (r.npc or r.object) then return end
  -- the same kind of place elsewhere is fine too (the nearest changed as you walked)
  if g and g.kind == r.kind then return end
  CW.Log("route to %s no longer needed: ended", r.name)
  CW.EndRoute()
end

-- The quick buy key: what a click on the Quick buy button does, without going to the button.
function Craftwright_QuickBuy()
  if not CW.ready or not CW.On() then return end
  if CW.FlipQuick() then
    if CW.UI.QuickSync then CW.UI.QuickSync(true) end
    CW.Changed()
  end
end

-- The keybind and /cw next.
function Craftwright_Next()
  if not CW.ready then return end
  if not CW.On() then CW.Say(OFF_SAY) return end
  -- closed, Craftwright does nothing on its own, the key included: it opens the window, to show what's next
  if not CW.UI.Shown() then CW.Replan() CW.UI.Show() return end
  local a = CW.Action()
  if a.quiet and a.key == false then return end   -- nothing planned: the key does nothing, a click on the button asks
  if a.run and a.key ~= false then
    a.run()
    CW.Changed()
  elseif a.useItem then
    CW.Msg("Click the button to learn it (the game wants a click to use an item).", "warn")
  elseif a.kind == "warn" or a.key == false then
    CW.Msg("Click the button to confirm this one.", "warn")
  elseif a.kind == "info" and UIErrorsFrame then
    UIErrorsFrame:AddMessage(a.label .. (a.sub and (": " .. a.sub) or ""), 1, 0.82, 0)
  end
end

---------------------------------------------------------------------------------------------------------------------
-- Fresh prices: when the auction house opens, search each material of the next steps (and what they make), one at a
-- time, then re-plan.

function CW.RefreshList(all)
  local ids, seen = {}, {}
  local function add(id)
    if not id or seen[id] or CW.Vendor(id) then return end
    seen[id] = true
    local b = S.books[id]
    if all or not b or CW.Now() - b.t > 300 then ids[#ids + 1] = id end
  end
  local steps = S.plan and S.plan.steps or {}
  for i = 1, #steps do
    local r = K.Known.Recipe(steps[i].spell)
    for j = 1, #(r and r.reagents or {}), 2 do
      local mk = steps[i].make and steps[i].make[r.reagents[j]]
      local ir = mk and K.Known.Recipe(mk.spell)
      if ir then
        for k = 1, #ir.reagents, 2 do add(ir.reagents[k]) end
      else
        add(r.reagents[j])
      end
    end
    if r and DB.resale == "ah" then add(r.item) end
    for _, l in ipairs(CW.StepLearns(steps[i])) do if l.src.item then add(l.src.item) end end
    if #ids >= 24 then break end
  end
  for _, t in ipairs(CW.Listables()) do add(t.id) end
  return ids
end

-- When the auction house opens and no full scan can run (the game allows one every 15 minutes), the crafts in the
-- money list and their materials are searched one at a time instead, after the route's: fresh prices for it.
function CW.MoneyRefresh()
  if not S.ctx.ah or S.refresh or not CW.Profit then return end
  if not ((CW.UI.Shown and CW.UI.Shown()) or (CW.UI.MoneyShown and CW.UI.MoneyShown())) then return end
  local mw = MW()
  if mw and mw.CanScan then
    local okScan = mw.CanScan()
    local mdb = mw.I and mw.I.DB and mw.I.DB()
    if okScan and mdb and mdb.autoScan then return end   -- a full scan is on its way
  end
  local ok, rows = pcall(CW.Profit.Find, DB.moneyScope or "mine")
  if not ok then return end
  local ids, seen = {}, {}
  local function add(id)
    if not id or seen[id] or CW.Vendor(id) then return end
    seen[id] = true
    local b = S.books[id]
    if not b or CW.Now() - b.t > 600 then ids[#ids + 1] = id end
  end
  for _, r in ipairs(rows) do
    if not DB.moneySkill or r.skill == DB.moneySkill then
      add(r.item)
      for _, m in ipairs(r.mats or {}) do
        add(m.id)
        local mr = m.maker and K.Known.Recipe(m.maker)
        for j = 1, #(mr and mr.reagents or {}), 2 do add(mr.reagents[j]) end
      end
    end
  end
  if #ids == 0 then return end
  S.refresh = { queue = ids, total = #ids, done = 0, money = true }
  CW.Log("money refresh %d items", #ids)
  CW.Changed()
end

function CW.StartRefresh(all)
  if not S.ctx.ah or S.refresh then return end
  local ids = CW.RefreshList(all)
  if #ids == 0 then
    if all then CW.Msg("Prices are already fresh.") end
    return
  end
  S.refresh = { queue = ids, total = #ids, done = 0 }
  CW.Log("refresh %d items", #ids)
  CW.Changed()
end

local function Answered(id)
  local rf = S.refresh
  if rf and rf.cur == id then rf.cur, rf.done, rf.miss = nil, rf.done + 1, 0 end
end

local function PumpRefresh()
  local rf = S.refresh
  if not rf then return end
  if not S.ctx.ah then S.refresh = nil return end
  -- something you clicked is waiting on the auction house: its search and purchase go first
  if S.quote or S.offer or S.checking or S.flipBuy or S.listing then return end
  if rf.cur and GetTime() > rf.deadline then
    CW.Log("refresh: no answer for %d", rf.cur)
    rf.cur, rf.done, rf.miss = nil, rf.done + 1, (rf.miss or 0) + 1
    if rf.miss >= 3 then
      S.refresh = nil
      CW.Msg("The auction house isn't answering searches. Stopped checking prices.", "warn")
      CW.Changed()
      return
    end
  end
  if rf.cur then return end
  if #rf.queue == 0 then
    S.refresh = nil
    S.refreshed = CW.Now()
    if CW.Profit then CW.Profit.cache = nil end
    if rf.money then CW.UI.MoneyStale() else C_Timer.After(0.5, CW.MoneyRefresh) end
    CW.Replan()
    local pv = CW.preview
    if pv and not pv.running then CW.PlanAny(pv.skill, pv.from, pv.to) end
    return
  end
  if AHReady() then
    local id = table.remove(rf.queue, 1)
    rf.cur, rf.deadline = id, GetTime() + 5
    MW().AH.Search(id)
  end
  CW.Changed()
end

---------------------------------------------------------------------------------------------------------------------
-- Events

local ev = CreateFrame("Frame")
local handlers = {}
local function On(event, fn)
  handlers[event] = fn
  ev:RegisterEvent(event)
end
-- Turned off (/cw off), only loading runs: nothing Craftwright does on its own (CW.SetOn, below).
local WHILE_OFF = { ADDON_LOADED = true, PLAYER_LOGIN = true, GET_ITEM_INFO_RECEIVED = true }
ev:SetScript("OnEvent", function(_, event, ...)
  local fn = handlers[event]
  if fn and (WHILE_OFF[event] or not (DB and DB.off)) then
    local ok, err = pcall(fn, ...)
    if not ok then CW.Log("%s error: %s", event, tostring(err)) end
  end
end)

-- Master switch (DB.off; on for every save until turned off). Off, the window hides and everything Craftwright does
-- on its own stops: opening with the profession window, searching prices at the auction house, pointing the way and
-- marking nameplates, learning at trainers, taking from the mailbox, the list at the auction house, watching for
-- vendor flips there and counting flips sold at a vendor, and the money list's refresh. The ticker does nothing. The
-- tabs on the profession and auction house windows stay. Saved data stays as it is: flips bought stay in the flip
-- book, but one sold to a vendor while it's off isn't counted. This is apart from Craftwright_Toggle (show or hide
-- the window, on its key).
function CW.On() return not (DB and DB.off) end

local OFF_SAY = "Craftwright is off. /cw on to turn it on."
CW.OFF_SAY = OFF_SAY

function CW.SetOn(on)
  if not DB then return end
  if on == CW.On() then
    CW.Say(on and "already on." or "already off. /cw on to turn it on.")
    return
  end
  if not on then
    if S.route then pcall(CW.EndRoute) end
    if CW.CancelPurchase then pcall(CW.CancelPurchase) end
    S.flipRun, S.watch, S.mwatch, S.refresh = nil, nil, nil, nil
    DB.off = true
    if CW.UI and CW.UI.HideAll then CW.UI.HideAll() end
    CW.Say("off. Nothing runs on its own until /cw on. Your plans and saved data stay. Flips sold to a vendor while it's off aren't counted.")
  else
    DB.off = nil
    -- where you are now: the windows that opened while it was off
    local function shown(name) local w = rawget(_G, name) return w and w.IsShown and w:IsShown() and true or false end
    S.ctx.ah = shown("AuctionHouseFrame") or shown("AuctionFrame")
    S.ctx.merchant = shown("MerchantFrame")
    S.ctx.mail = shown("MailFrame")
    S.ctx.bank = shown("BankFrame")
    S.ctx.trainer = shown("ClassTrainerFrame")
    if CW.ready then CW.Replan() end
    CW.Say("on.")
  end
  if CW.UI and CW.UI.SyncOnOff then CW.UI.SyncOnOff() end
  CW.Changed()
end

-- A window opened where a route led: the route is done.
local function Arrived(kind)
  if S.route and (S.route.kind == kind or (kind == "vendor" and S.route.kind ~= "station")) then CW.EndRoute() end
end

local function Init()
  CraftwrightDB = CraftwrightDB or {}
  DB = CraftwrightDB
  -- 0.8.10: gear has a minimum of its own; flips that were off stay off
  if DB.flipMinGear == nil and DB.flipMin == false then DB.flipMinGear = false end
  for k, v in pairs(DEFAULTS) do
    if DB[k] == nil then DB[k] = type(v) == "table" and {} or v end
  end
  -- 0.2.2: crafts are vendored by default, so the plan counts what a vendor pays for them, not the AH
  if (DB.version or 0) < 3 then DB.resale = "vendor" DB.sell = nil DB.version = 3 end
  -- 0.5.1: Craftwright opens only with /cw (or the profession menu); the profession window no longer opens it
  if DB.version < 4 then DB.autoOpen = false DB.version = 4 end
  -- 0.5.2: recipes to learn are only ones you can get (and their price counts), so planning with them is on
  if DB.version < 5 then DB.learn = true DB.version = 5 end
  -- 0.5.6: making for sale starts from what you hold, and buys no more than a stack beyond it; a bigger job from
  -- before (a whole market's day of something) is dropped
  if DB.version < 6 then
    for char, j in pairs(DB.job or {}) do
      if (j.n or 0) - (j.done or 0) > 40 then DB.job[char] = nil DB.droppedJob = j end
    end
    DB.version = 6
  end
  -- charts moved to Marketwright, which keeps prices through the day for every item
  if DB.version < 7 then DB.intraday, DB.watch = nil, nil DB.version = 7 end
  -- vendor prices kept before an item was known not to sell to vendors: nothing
  for id in pairs(DB.sellPrices or {}) do
    if CW.VendorPrice(id, 1) == 0 then DB.sellPrices[id] = 0 end
  end
end

On("ADDON_LOADED", function(name) if name == "Craftwright" then Init() CW.LogStart() end end)
-- "Interface action failed because of an AddOn": which addon and which call, in the log
local function Blocked(addon, fn)
  CW.Log("BLOCKED: %s called %s", tostring(addon), tostring(fn))
  if tostring(fn):find("StartCommoditiesPurchase") and DB then
    DB.startByClick = true
    local q = S.quote
    if q and q.flip and not q.total then S.quote = nil S.flipReady = q.flip.row end
    CW.Msg("The game wants a click for the price. Click to buy.", "warn")
  end
  if tostring(fn):find("ConfirmCommoditiesPurchase") and DB then
    DB.confirmByClick = true
    local q = S.quote
    if q and q.confirmed then q.confirmed, q.auto = nil, nil end
    CW.Msg("The game wants a click to pay. Click to buy.", "warn")
  end
end
On("ADDON_ACTION_BLOCKED", Blocked)
On("ADDON_ACTION_FORBIDDEN", Blocked)

---------------------------------------------------------------------------------------------------------------------
-- Recipes as the game has them. Hammerprice's recipe list keeps one number for how many a craft makes (3 for one the
-- game says makes 1-5) and its own copy of the materials. The game's own recipe (C_TradeSkillUI.GetRecipeSchematic)
-- says both: what it makes at least and at most, and each material and how many. When the game answers, its answer is
-- kept (DB.gameRecipes[spell] = { min, max, reagents }) and used; when it doesn't (a recipe it hasn't loaded),
-- Hammerprice's is used and the tooltip says so. A range counts as its middle: 1-5 as 3.

CW.gameRec = { copies = {}, asked = {} }

-- The game's answer for a recipe: { min, max, reagents = { id, qty, ... } }, or nil.
function CW.AskGameRecipe(spell)
  local api = rawget(_G, "C_TradeSkillUI")
  if not (api and api.GetRecipeSchematic) then return nil end
  local ok, s = pcall(api.GetRecipeSchematic, spell, false)
  if not ok or type(s) ~= "table" then return nil end
  local min, max = tonumber(s.quantityMin), tonumber(s.quantityMax)
  if not (min and max and min > 0 and max >= min) then return nil end
  local basic = Enum and Enum.CraftingReagentType and Enum.CraftingReagentType.Basic or 1
  local reagents = {}
  for _, slot in ipairs(s.reagentSlotSchematics or {}) do
    local rg = slot.reagents and slot.reagents[1]
    if (slot.reagentType == nil or slot.reagentType == basic) and slot.required ~= false and rg and rg.itemID
       and (slot.quantityRequired or 0) > 0 then
      reagents[#reagents + 1] = rg.itemID
      reagents[#reagents + 1] = slot.quantityRequired
    end
  end
  if #reagents == 0 then return nil end
  return { min = min, max = max, reagents = reagents }
end

-- What the game said about a recipe, asked once a session (again once a profession window has opened), kept.
function CW.GameRecipe(spell)
  local saved = DB and DB.gameRecipes
  local g = saved and saved[spell]
  if g then return g end
  local R = CW.gameRec
  if R.asked[spell] then return nil end
  R.asked[spell] = true
  g = CW.AskGameRecipe(spell)
  if g and DB then
    DB.gameRecipes = DB.gameRecipes or {}
    DB.gameRecipes[spell] = g
  end
  return g
end

-- Hammerprice's recipe with the game's numbers in it (a copy: Hammerprice's own stays as it is). r.fromGame when
-- the game answered; r.makesMin and r.makesMax, what one craft makes at least and at most.
function CW.WithGame(r)
  if not r then return nil end
  local g = CW.GameRecipe(r.spell)
  if not g then return r end
  local R = CW.gameRec
  local c = R.copies[r.spell]
  if c and c.base == r and c.game == g then return c end
  c = {}
  for k, v in pairs(r) do c[k] = v end
  c.base, c.game, c.fromGame = r, g, true
  c.makes = (g.min + g.max) / 2
  c.makesMin, c.makesMax = g.min, g.max
  c.reagents = g.reagents
  R.copies[r.spell] = c
  return c
end

-- Hammerprice's crafting kit, as Craftwright sees it: its recipes through CW.WithGame, everything else its own.
function CW.GameKit(base)
  local known = setmetatable({
    Recipe = function(spell) return CW.WithGame(base.Known.Recipe(spell)) end,
    Recipes = function(...)
      local out = {}
      for i, r in ipairs(base.Known.Recipes(...) or {}) do out[i] = CW.WithGame(r) end
      return out
    end,
  }, { __index = base.Known })
  return setmetatable({ Known = known, base = base }, { __index = base })
end

On("PLAYER_LOGIN", function()
  if not DB then Init() end
  -- another auction house in use (a neutral one, or back): this one's searches don't price that one
  local mwM = rawget(_G, "Marketwright")
  if mwM and mwM.OnMarket then mwM.OnMarket(function() S.books = {} CW.Changed() end) end
  -- searches that found none at a neutral auction house, from before Marketwright told them apart: not your faction's
  if mwM and mwM.NeutralVisit and mwM.HomeKey and DB.gone then
    local g = DB.gone[mwM.HomeKey()] or {}
    for id, t in pairs(g) do if mwM.NeutralVisit(t) then g[id] = nil end end
  end
  HP = _G.Hammerprice
  K = HP and HP.Craft
  if not (K and K.OnReady) then
    CW.Say("needs Hammerprice and Hammerprice Crafting enabled.")
    return
  end
  K = CW.GameKit(K)
  CW.HP, CW.K = HP, K
  if CW.Profit then CW.Profit.Init() end
  K.OnReady(function()
    local ok, err = pcall(CW.UI.Build)
    if not ok then
      CW.Log("build error: %s", tostring(err))
      CW.Say("|cffff6060couldn't build its window:|r " .. tostring(err))
      return
    end
    CW.ready = true
    CW.Replan()
    if (DB.shown or not DB.seen) and CW.On() then
      DB.seen = true
      CW.UI.Show()
    end
    if CW.UI.Minimap then pcall(CW.UI.Minimap) end
    CW.Say(CW.On() and "ready. Type |cffffd100/cw|r, or click the hammer tab beside your profession window."
      or "loaded, and off. /cw on to turn it on.")
    local dj = DB.droppedJob
    if dj then
      DB.droppedJob = nil
      local r = K.Known.Recipe(dj.spell)
      CW.Say("stopped making " .. (dj.n or 0) .. " " .. (r and CW.ItemName(r.item) or "of a craft") .. ": far more than sells. "
        .. "Crafts that make money (/cw money) now make what your materials make first.")
    end

    if MW() and MW().AH then
      -- answers to our searches (and anyone's through Marketwright): the order book, and what it changes
      MW().AH.OnResults(function(kind, id, ls, full)
        Answered(id)
        CW.MoneyWatched(id)
        local chk = S.checking
        if chk and chk.id == id then S.checking = nil end
        local flip = chk and chk.id == id and chk.flip
        if not full and #ls == 0 then
          -- no answer came: not a "none listed"
          if flip then CW.Msg("No answer from the auction house. Click again.", "bad") end
          if S.offer and not S.offer.l and S.offer.id == id then S.offer = nil CW.Msg("No answer from the auction house. Press again.", "bad") end
          CW.Changed()
          return
        end
        SetBook(id, ls, kind == "commodity")
        if full then PriceIn(id) end
        if flip then
          CW.FlipLive(flip, kind, ls, chk.go)
          if chk.waited and flip.live then CW.FlipPing(flip) end
        end
        if full then CW.FlipWatched(id, ls, kind) end
        local o = S.offer
        if kind == "item" and o and not o.l and id == o.id then
          local best
          for _, l in ipairs(ls) do
            if (l.buyout or 0) > 0 and (l.qty == 1 or l.each) and not l.own and (not best or l.price < best.price) then best = l end
          end
          if best then o.l = { auctionID = best.auctionID, buyout = best.each and best.price or best.buyout }
          else
            S.offer = nil
            CW.Msg("None listed right now.", "bad")
            for _, row in ipairs(S.ahList and S.ahList.rows or {}) do
              if row.kind == "recipe" and row.id == id then row.none = true end
            end
          end
        end
        CW.Changed()
      end)
      MW().AH.OnPosted(function(id, n) Listed(id, n) end)
      MW().AH.OnError(function(text)
        if S.listing then S.listing = nil CW.Msg(text, "bad") CW.Changed() end
      end)
      MW().AH.OnBought(function(auctionID)
        if CW.FlipBought(auctionID) then CW.Changed() return end
        if S.offer and S.offer.confirmed then
          local id = S.offer.id
          S.offer = nil
          CW.NoteBought(id, 1)
          CW.AHDone("recipe", id, 1)
          CW.Msg("Bought " .. CW.ItemName(id) .. ". Get it from your mailbox.", "good")
        end
      end)
    end
    HP:On("HP_SCAN_DONE", function() CW.Log("full scan done") CW.ReplanSoon(1) end)
    -- a full scan saved for the desktop app: count what sold since the one before
    HP:On("HP_EXPORT_PENDING", function() C_Timer.After(2, CW.UpdateDemand) end)
    C_Timer.After(15, CW.UpdateDemand)
    -- a Marketwright scan read: new prices and sales
    local MWA = rawget(_G, "Marketwright")
    if MWA and MWA.OnUpdate then
      MWA.OnUpdate(function()
        if CW.Profit then CW.Profit.cache = nil end
        if DB.off then return end
        CW.ReplanSoon(1)
        local pv = CW.preview
        if pv and not pv.running and CW.UI.PlannerShown and CW.UI.PlannerShown() then
          C_Timer.After(1.5, function() CW.PlanAny(pv.skill, pv.from, pv.to) end)
        end
      end)
    end
    -- the auction house's own list showed prices (you typed a name there): the money list shows them too
    -- and a search's answer too: worked out again no more than every 6 seconds (the list is the whole market's), at
    -- once for something you typed
    if MWA and MWA.OnLook then
      local gen, lastAt = 0, -100
      local pending
      MWA.OnLook(function(_, kind)
        if DB.off then return end
        -- a sweep of ours: like a search (and its finds go to the flips)
        local ours = kind == "browse" and MWA.AH and MWA.AH.Sweeping and MWA.AH.Sweeping()
        if ours then kind = "search" end
        if kind == "browse" then S.bgQuiet = GetTime() + 4 end   -- you're using the house's list: our searches wait
        if CW.Profit then CW.Profit.cache = nil end
        if not (CW.UI.MoneyShown and CW.UI.MoneyShown()) then return end
        local wait = kind == "browse" and 0.5 or math.max(0.5, 6 - (GetTime() - lastAt))
        local at = GetTime() + wait
        if pending and pending <= at then return end
        gen, pending = gen + 1, at
        local mine = gen
        C_Timer.After(wait, function()
          if mine ~= gen then return end
          pending, lastAt = nil, GetTime()
          if CW.UI.MoneyShown() then CW.UI.MoneyStale() end
        end)
      end, "money list")
    end

  end)
end)

On("COMMODITY_PRICE_UPDATED", function(unit, total)
  local q = S.quote
  if q and not q.total and not q.confirmed then
    q.unit, q.total, q.readyAt = unit, total, GetTime() + 0.35
    CW.Log("quote in: %s total", CW.Money(total))
    -- a vendor flip: bought only at what the check found (or less), so every unit is one a vendor pays more for. Any
    -- dearer (some sold since, and the game fills the rest from listings above them) and it isn't bought.
    if q.flip then
      if total >= q.flip.worth or total > q.flip.expect then
        q.flip.row.live = nil
        q.flip.row.noDirect = true   -- what was seen is wrong now: the next press checks
        CW.Log("flip: %d x %d quoted %s (checked at %s, a vendor pays %s): not bought", q.n, q.id, CW.Money(total),
          CW.Money(q.flip.expect), CW.Money(q.flip.worth))
        CW.CancelPurchase(total >= q.flip.worth and "Dearer now than a vendor pays. Not bought."
          or (q.flip.direct and "Not worth it at today's prices. Press to check." or "Some sold since the check. Click to check again."))
        CW.Changed()
        return
      end
      if not DB.confirmByClick then
        q.auto = true
        C_Timer.After(0.4, function()
          if S.quote == q and not q.confirmed then
            q.auto = nil
            CW.ConfirmPurchase()
          end
        end)
      end
      CW.Changed()
      return
    end
    -- buying the list: what was expected (or near it) is paid without a second click
    if q.shop and not DB.confirmByClick and q.expect and q.expect > 0 and total <= q.expect * 1.15 + 100 then
      q.auto = true
      C_Timer.After(0.4, function()
        if S.quote == q and not q.confirmed then
          q.auto = nil
          CW.ConfirmPurchase()
        end
      end)
    end
    CW.Changed()
  end
end)
On("COMMODITY_PRICE_UNAVAILABLE", function()
  local q = S.quote
  if q and not q.confirmed and q.flip then   -- fewer listed than the check found: check again
    q.flip.row.live = nil
    q.flip.row.noDirect = true   -- what was seen is wrong now: the next press checks
    S.quote = nil
    CW.Msg("Fewer listed than the check found. Click to check again.", "bad")
    return
  end
  if S.quote and not S.quote.confirmed then S.quote = nil CW.Msg("No price came back. Press again.", "bad") end
end)
On("COMMODITY_PURCHASE_SUCCEEDED", function()
  local q = S.quote
  if not (q and q.confirmed) then return end
  S.quote = nil
  local b = S.books[q.id]
  if b then  -- what we bought is gone from the book
    local left = q.n
    for _, l in ipairs(b.list) do
      local take = math.min(left, l.qty)
      l.qty, left = l.qty - take, left - take
      if left <= 0 then break end
    end
    SetBook(q.id, b.list)
  end
  if q.flip then   -- to sell to a vendor: not the route's
    local row = q.flip.row
    row.got, row.spent = (row.got or 0) + q.n, (row.spent or 0) + q.total
    CW.FlipNoteBuy(q.id, q.n, q.total)
    CW.Log("flip: bought %d x %d for %s", q.n, q.id, CW.Money(q.total))
    local left = (q.flip.all or q.n) - q.n
    if q.flip.part and left > 0 then
      -- what your gold paid for: the rest stays on the list, checked again on the next click
      row.n, row.cost = left, math.max(0, (q.flip.allCost or q.total) - q.flip.expect)
      row.profit, row.live = row.sell * row.n - row.cost, nil
      CW.Msg("Bought " .. q.n .. " " .. CW.ItemName(q.id) .. ": +" .. CW.Money(q.flip.worth - q.total) .. ". " .. left .. " left", "good")
      return
    end
    row.n, row.cost, row.profit = 0, 0, 0
    row.done, row.doneAt, row.live = true, CW.Now(), nil
    if S.flipReady == row or not S.flipReady then S.flipReady = CW.FlipBestReady() end
    CW.Msg("Bought " .. q.n .. " " .. CW.ItemName(q.id) .. ": +" .. CW.Money(q.flip.worth - q.total) .. " at a vendor", "good")
    return
  end
  CW.NoteBought(q.id, q.n)
  CW.AHDone("buy", q.id, q.n)
  if q.shop and S.shop then S.shop.done = S.shop.done + 1 end
  CW.Msg("Bought " .. q.n .. " " .. CW.ItemName(q.id) .. " for " .. CW.Money(q.total) .. ". It comes by mail.", "good")
end)
On("COMMODITY_PURCHASE_FAILED", function()
  if S.quote and S.quote.confirmed then S.quote = nil CW.Msg("That purchase failed. Press to try again.", "bad") end
end)
On("AUCTION_HOUSE_SHOW", function()
  S.ctx.ah = true
  Arrived("ah")
  CW.Changed()
  C_Timer.After(1, function()
    -- the deposits of the money list's crafts, read while the house is open (kept a week)
    local mw = MW()
    if CW.ready and CW.Profit and mw and mw.AH and mw.AH.DepositEach then
      local ok, rows = pcall(CW.Profit.Find, DB.moneyScope or "mine")
      if ok then for _, r in ipairs(rows or {}) do pcall(mw.AH.DepositEach, r.item) end end
    end
    if not (CW.ready and DB.autoRefresh) then return end
    if CW.UI.Shown() then CW.StartRefresh(false) end
    if not S.refresh then CW.MoneyRefresh() end
  end)
end)
On("AUCTION_HOUSE_CLOSED", function()
  S.ctx.ah = false
  CW.CancelPurchase()
  S.offer, S.refresh, S.checking, S.listing, S.shop, S.ahList, S.shopClosed = nil, nil, nil, nil, nil, nil, nil
  S.flipBuy, S.flipReady, S.flips, S.flipRun, S.watch = nil, nil, nil, nil, nil
  S.flipAuto, S.flipWant, S.flipHeard = nil, nil, nil
  CW.Changed()
end)
On("MERCHANT_SHOW", function()
  S.ctx.merchant = true
  pcall(CW.FlipWatchStart)
  Arrived("vendor")
  CW.Changed()
end)
On("MAIL_SHOW", function()
  S.ctx.mail = true
  S.mailFull, S.mailTries = nil, 0
  Arrived("mail")
  C_Timer.After(0.5, CW.AutoMail)
  CW.Changed()
end)
On("MAIL_CLOSED", function()
  S.ctx.mail = false
  if S.mailTaking then MailTakeDone("closed") end
  S.mailFull, S.mailTries = nil, nil
  CW.Changed()
  C_Timer.After(1, CW.CheckHoldings)
end)
On("MAIL_INBOX_UPDATE", function()
  if not S.ctx.mail then return end
  if not S.mailTaking then C_Timer.After(0.2, CW.AutoMail) end
  CW.Changed()
end)
On("BANKFRAME_OPENED", function() S.ctx.bank = true Arrived("bank") CW.Changed() end)
On("BANKFRAME_CLOSED", function() S.ctx.bank = false S.taking = nil CW.Changed() C_Timer.After(1, CW.CheckHoldings) end)
On("MERCHANT_CLOSED", function() pcall(CW.FlipWatchEnd) S.ctx.merchant = false CW.Changed() end)
On("TRAINER_SHOW", function()
  S.ctx.trainer = true
  S.trainerAt = GetTime()
  S.atTrainer = NpcOf and NpcOf("npc") or nil
  C_Timer.After(2.1, CW.Changed)
  CW.Log("trainer open: %s (npc %s)", tostring(UnitName and UnitName("npc")), tostring(S.atTrainer))
  Arrived("trainer")
  C_Timer.After(0.3, function() if CW.ready then CW.AutoLearn() end end)
  C_Timer.After(2.2, function() if CW.ready then CW.RecordTrainer() end end)
  CW.Changed()
end)
On("TRAINER_CLOSED", function() S.ctx.trainer = false S.learning = nil S.autoLearned = nil CW.Changed() end)
On("TRAINER_UPDATE", function()
  for spell in pairs(S.learning or {}) do
    if select(3, CW.TrainerService(spell)) ~= "available" then Learned(spell) end
  end
  if S.ctx.trainer and not S.autoLearned then C_Timer.After(0.1, function() if CW.ready then CW.AutoLearn() end end) end
  if CW.ready then CW.RecordTrainer() end
  CW.Changed()
end)
On("GOSSIP_SHOW", function() if CW.ready then CW.TrainerGossip() end end)
On("NEW_RECIPE_LEARNED", function(spell) Learned(spell) end)
-- Opening without a window: every other frame that hears TRADE_SKILL_SHOW (Blizzard's, which shows its window,
-- Hammerprice's, other addons') stops hearing it until this one has come; they hear it again right after, or after 3
-- seconds if it never comes. Ours keeps hearing it.
local quieted
function CW.Unquiet()
  if not quieted then return end
  local list = quieted
  quieted = nil
  for _, f in ipairs(list) do pcall(f.RegisterEvent, f, "TRADE_SKILL_SHOW") end
  CW.Log("quiet: %d frames hear TRADE_SKILL_SHOW again", #list)
end
function CW.Quiet()
  if quieted or not EnumerateFrames or (InCombatLockdown and InCombatLockdown()) then return false end
  quieted = {}
  local f = EnumerateFrames()
  while f do
    if f ~= ev and f.IsEventRegistered and f:IsEventRegistered("TRADE_SKILL_SHOW")
       and not (f.IsProtected and f:IsProtected()) then
      if pcall(f.UnregisterEvent, f, "TRADE_SKILL_SHOW") then quieted[#quieted + 1] = f end
    end
    f = EnumerateFrames(f)
  end
  CW.Log("quiet: %d frames won't hear TRADE_SKILL_SHOW", #quieted)
  C_Timer.After(3, function()
    if S.opening and GetTime() - S.opening.at >= 3 then S.opening = nil CW.Changed() end
    CW.Unquiet()
  end)
  return true
end

On("TRADE_SKILL_SHOW", function()
  S.ctx.prof = true
  CW.gameRec.asked = {}   -- its recipes are loaded now: ask the game again about the ones it didn't answer
  local o = S.opening
  S.opening = nil
  if o and o.quiet then
    S.openSkill, S.quietOpen = o.skill, true
    C_Timer.After(0, CW.Unquiet)
  else
    S.openSkill, S.quietOpen = K and K.Profession.Open() or nil, false
  end
  if CW.ready then
    CW.UI.Attach()
    if not S.quietOpen and DB.autoOpen and not CW.UI.Shown() then CW.UI.Show() end
    C_Timer.After(0.6, CW.Replan)
  end
  CW.Changed()
end)
On("TRADE_SKILL_CLOSE", function()
  S.ctx.prof = false
  S.openSkill, S.quietOpen = nil, false
  if S.crafting then CW.CraftStopped("interrupted") end
  CW.Changed()
end)
On("UNIT_SPELLCAST_START", function(unit, _, spell)
  if unit == "player" and S.crafting and spell == S.crafting.spell then
    S.crafting.started, S.crafting.lastAt = true, GetTime()
  end
end)
-- "Inventory is full." and the like, while crafting
On("UI_ERROR_MESSAGE", function(_, msg)
  if type(msg) ~= "string" then return end
  -- "The merchant doesn't want that item": what was just sold from your bags isn't bought by vendors
  local low0 = msg:lower()
  if S.ctx.merchant and (msg == (ERR_VENDOR_DOESNT_BUY or "") or low0:find("want that item", 1, true)) then
    local u = S.lastUse
    if u and GetTime() - u.t < 3 then CW.NoVendor(u.id) end
  end
  -- "You're doing that too fast" at the auction house: our searches stop for a bit, so yours goes through
  if S.ctx.ah and low0:find("too fast", 1, true) then
    S.bgQuiet = math.max(S.bgQuiet or 0, GetTime() + 10)
    local A = MW() and MW().AH
    if A and A.Sweeping and A.Sweeping() and A.SweepEnd then A.SweepEnd(false) end
    CW.Log("auction house: too fast, searches wait 10 s")
  end
  local full = msg == (ERR_INV_FULL or "") or msg == (ERR_BAG_FULL or "") or msg:lower():find("full") ~= nil
  S.lastError = { msg = msg, t = GetTime(), full = full }
  if full and S.crafting then CW.CraftStopped("bags") end
  local low = msg:lower()
  if low:find("anvil") then S.needStation = "anvil" CW.Changed()
  elseif low:find("forge") then S.needStation = "forge" CW.Changed() end
end)
On("UNIT_SPELLCAST_SUCCEEDED", function(unit, _, spell)
  if unit ~= "player" or not CW.ready then return end
  local r = K.Known.Recipe(spell)
  if r and r.item then
    local made = DB.made[CW.Char()] or {}
    DB.made[CW.Char()] = made
    made[r.item] = (made[r.item] or 0) + (r.makes or 1)
    local job = DB.job and DB.job[CW.Char()]
    if job and job.spell == spell then
      job.done = (job.done or 0) + (r.makes or 1)
      if job.done >= job.n then C_Timer.After(0.5, CW.Replan) end
    end
  end
  local c = S.crafting
  if c and spell == c.spell then
    S.needStation = nil
    c.done, c.started, c.lastAt = c.done + 1, true, GetTime()
    if c.done >= c.total then
      S.crafting = nil
      S.lastRun = nil
      C_Timer.After(0.6, CW.Replan)
    else
      -- leveling: once your target's reached, or the recipe's gone grey, the rest of the run would use materials for
      -- nothing: stopped there (a moment later, when the skill has gone up)
      C_Timer.After(0.4, function() CW.StopAtTarget(spell) end)
    end
    CW.Changed()
  end
end)

function CW.StopAtTarget(spell)
  local c = S.crafting
  if not (c and c.spell == spell and S.prof) then return end
  -- crafting to sell (a money-list job), or a material the next craft uses: made for what they're for, not for skill
  local job = DB.job and DB.job[CW.Char()]
  if job then return end
  local rank, max
  for _, p in ipairs(CW.Professions()) do if p.skill == S.prof.skill then rank, max = p.rank, p.max end end
  local r = K.Known.Recipe(spell)
  if not rank then return end
  local why
  if S.target and rank >= S.target then why = "Reached " .. rank .. ", your target"
  elseif max and max > 0 and rank >= max and (not S.target or S.target > max) then
    why = "Reached " .. rank .. ", the most until you train the next rank"
  elseif r and r.grey and rank >= r.grey and not c.material then why = CW.RecipeName(spell) .. " is grey now" end
  if not why then return end
  if C_TradeSkillUI and C_TradeSkillUI.StopRecipeRepeat then pcall(C_TradeSkillUI.StopRecipeRepeat) end
  S.crafting, S.lastRun = nil, nil
  CW.Log("crafting stopped at %d (%s) after %d of %d", rank, why, c.done, c.total)
  CW.Msg(why .. ": stopped crafting after " .. c.done .. ", to save the materials.", "good")
  C_Timer.After(0.6, CW.Replan)
  CW.Changed()
end
local function Stopped(unit, _, spell)
  local c = S.crafting
  if unit == "player" and c and spell == c.spell then CW.CraftStopped("interrupted") end
end
On("UNIT_SPELLCAST_INTERRUPTED", Stopped)
On("UNIT_SPELLCAST_FAILED", Stopped)
-- What you hold of the profession's materials changed from what the plan was made with (mail landing in your bags
-- after the mailbox already shows it gone, a bank trip, an auction arriving): plan again. Not mid-craft or mid-take,
-- when it changes on its way to settling.
function CW.HoldingsMoved()
  if not (CW.ready and S.plan and S.planOwned) then return false end
  if S.crafting or S.selling or S.taking or S.mailTaking or S.quote then return false end
  for id, n in pairs(S.planOwned) do
    local bags, bank, mail = CW.Held(id)
    if bags + bank + mail ~= n then return true, id end
  end
  return false
end
local function CheckHoldings()
  local moved, id = CW.HoldingsMoved()
  if moved then
    CW.Log("what you hold changed (%s): re-planning", CW.ItemName(id))
    CW.ReplanSoon(1)
  end
end
CW.CheckHoldings = CheckHoldings
On("BAG_UPDATE_DELAYED", function()
  if S.ctx.merchant then pcall(CW.FlipWatch) end
  S.settleUntil = GetTime() + 1.5
  CW.Changed()
  C_Timer.After(0.5, CheckHoldings)
end)
On("NAME_PLATE_UNIT_ADDED", function(unit) if S.route then CW.PlateAdded(unit) end end)
On("NAME_PLATE_UNIT_REMOVED", function(unit) if S.route then CW.PlateRemoved(unit) end end)
On("PLAYER_MONEY", function() if S.ctx.merchant then pcall(CW.FlipWatch) end CW.Changed() end)
On("SKILL_LINES_CHANGED", function() if CW.ready then C_Timer.After(0.3, CW.Replan) end end)
On("GET_ITEM_INFO_RECEIVED", function(id)
  SellArrived(id)
  if id and CW.pending[id] then CW.pending[id] = nil CW.Changed() end
end)

-- Timeouts, the refresh and the selling run, and the skill-up check.
local tick = 0
C_Timer.NewTicker(0.2, function()
  if not CW.ready or (DB and DB.off) then return end
  tick = tick + 1
  CW.PumpSellPrices()
  CW.PumpFlipWant()
  CW.PumpFlipWatch()
  if tick % 5 == 2 then CW.PumpMoneyWatch() end
  -- the list at the auction house: its "last checked" and scan countdown move on
  if tick % 5 == 4 and S.ctx.ah and CW.UI.ShopShown and CW.UI.ShopShown() then pcall(CW.UI.RenderShop) end
  -- once a second, with the window open: a trip that's due starts, one that isn't wanted any more ends
  if tick % 5 == 0 and DB.autoTravel and S.plan and CW.UI and CW.UI.Shown() then
    if S.route then CW.CheckRoute()
    else
      local ok, a = pcall(CW.Action)
      if ok then CW.AutoTravel(a) end
    end
  end
  local now = GetTime()
  local q = S.quote
  if q then
    if not q.total and now - q.at > 6 then CW.CancelPurchase("No price came back. Press again.")
    elseif q.confirmed and now - q.at > 10 then S.quote = nil CW.Msg("No answer from the auction house. Check your bags.", "bad")
    elseif q.total and not q.confirmed and now - q.at > 30 then CW.CancelPurchase() CW.Changed() end
  end
  local o = S.offer
  if o and ((not o.l and now - o.at > 6) or (o.confirmed and now - o.at > 10) or (o.l and not o.confirmed and now - o.at > 30)) then
    S.offer = nil
    CW.Changed()
  end
  if S.checking and now - S.checking.at > 10 then S.checking = nil CW.Changed() end
  local fb = S.flipBuy
  if fb and now - fb.at > 10 then
    S.flipBuy, fb.row.live = nil, nil
    CW.Msg("No answer from the auction house. Click to check again.", "bad")
  end
  local ls = S.listing
  if ls and ((not ls.confirm and now - ls.at > 10) or (ls.confirm and now - ls.at > 30)) then
    S.listing = nil
    if not ls.confirm then CW.Msg("No answer from the auction house. Check your auctions before listing again.", "bad") end
    CW.Changed()
  end
  local c = S.crafting
  if c and not c.started and now - c.at > 3 then
    S.crafting = nil
    CW.Msg("The craft didn't start. Is the profession window open?", "bad")
  elseif c and c.started then
    if UnitCastingInfo and UnitCastingInfo("player") then c.lastAt = now
    elseif now - (c.lastAt or c.at) > 3 then CW.CraftStopped("stalled") end
  end
  PumpRefresh()
  PumpSelling()
  PumpTaking()
  PumpMail()
  if S.route and tick % 3 == 0 then
    if S.route.kind == "station" then
      local d = CW.RouteVector()
      if d and d < 5 then CW.EndRoute() CW.Msg("You're at the " .. (S.needStation or "anvil") .. ". Craft away.", "good") end
    end
    CW.Changed()   -- the distance on the button
  end
  if S.msg and now > S.msg.untilT then S.msg = nil CW.Changed() end
  if tick % 5 == 0 and S.prof and not S.crafting and (CW.UI.Shown() or S.ctx.prof) then
    for _, p in ipairs(CW.Professions()) do
      if p.skill == S.prof.skill and p.rank and p.rank ~= S.planRank then CW.Replan() break end
    end
  end
end)

SLASH_CRAFTWRIGHT1 = "/cw"
SLASH_CRAFTWRIGHT2 = "/craftwright"
SlashCmdList.CRAFTWRIGHT = function(msg)
  msg = strtrim(string.lower(msg or ""))
  if msg == "log" and CW.UI and CW.UI.ShowLog then CW.UI.ShowLog() return end
  if msg == "on" or msg == "off" or msg == "toggle" then CW.SetOn(msg == "on" or (msg == "toggle" and not CW.On())) return end
  -- every guild add-on opens its settings this way (guild-addons/CLAUDE.md)
  if (msg == "settings" or msg == "options" or msg == "config") and CW.UI and CW.UI.ShowOpts then CW.UI.ShowOpts() return end
  if msg == "minimap" and DB then
    DB.minimapHide = not DB.minimapHide or nil
    if CW.UI and CW.UI.Minimap then CW.UI.Minimap() end
    CW.Say("minimap button: " .. (DB.minimapHide and "hidden (/cw minimap brings it back)" or "shown"))
    return
  end
  if (msg == "sets" or msg == "sets check") and CW.GearSets then
    if msg == "sets" then
      DB.setMarks = DB.setMarks == false
      CW.GearSets.Refresh()
      CW.Say("gear-set items marked in your bags and bank: " .. (DB.setMarks ~= false and "on" or "off") .. ". /cw sets check says what it finds.")
    else
      local names, n, slotwise, buttons = CW.GearSets.Check()
      if #names == 0 then
        CW.Say("no equipment sets saved on this character. Save one in the Equipment Manager and its items get marked.")
      else
        CW.Say(#names .. (#names == 1 and " set: " or " sets: ") .. table.concat(names, ", ") .. ". "
          .. (buttons == 0 and "Open your bags to see the marks." or (n .. (n == 1 and " item" or " items") .. " marked in the open bags."))
          .. (slotwise and "" or " (Matched by item, so a spare copy of a set item is marked too.)")
          .. (DB.setMarks == false and " Marks are off: /cw sets." or ""))
      end
    end
    return
  end
  if not CW.ready then CW.Say("not ready: needs Hammerprice and Hammerprice Crafting loaded. /cw log shows more.") return end
  if not CW.On() and msg ~= "debug" then CW.Say(OFF_SAY) return end
  if msg == "next" then Craftwright_Next()
  elseif msg == "log" then CW.UI.ShowLog()
  elseif msg == "debug" then DB.debug = not DB.debug CW.Say("debug " .. (DB.debug and "on" or "off"))
  elseif msg == "reset" then DB.pos = nil DB.scale = 1 CW.UI.Place() CW.Say("window position reset.")
  elseif msg == "money" or msg == "profit" then CW.UI.ShowMoney()
  elseif msg == "flips" or msg == "flip" then CW.SayFlips()
  elseif msg:match("^chat") then
    local tab = strtrim(msg:sub(5))
    local mw = rawget(_G, "Marketwright")
    if tab == "" then CW.Say("chat lines go to the " .. (DB.chatTab or "SI") .. " tab, if there is one. /cw chat <tab name> to change it.")
    else
      DB.chatTab = tab
      CW.Say((mw and mw.ChatFrame and mw.ChatFrame(tab)) and ("chat lines go to the " .. tab .. " tab now.") or ("no chat tab called " .. tab .. ": the main one for now."))
    end
  elseif msg == "stop" then CW.StopJob()
  elseif msg == "clear" then CW.SetIdle(true, "Nothing planned. /cw level to level again.")
  elseif msg == "level" then CW.SetIdle(false, "Leveling again.")
  elseif msg == "plan" or msg:find("^plan ") then
    local want = strtrim(msg:sub(5))
    local skill
    for _, p in ipairs(CW.PlanSkills()) do if want ~= "" and p.skill:lower():find(want, 1, true) == 1 then skill = p.skill end end
    CW.UI.ShowPlanner(skill)
  else Craftwright_Toggle() end
end

function Craftwright_Toggle()
  if not CW.ready then CW.Say("not ready yet. /cw log shows why.") return end
  if not CW.On() then CW.Say(OFF_SAY) return end
  if CW.UI.Shown() then CW.UI.Hide() else CW.Replan() CW.UI.Show() end
end

BINDING_HEADER_CRAFTWRIGHT = "Craftwright"
BINDING_NAME_CRAFTWRIGHT_NEXT = "Do the next step (the big button)"
BINDING_NAME_CRAFTWRIGHT_TOGGLE = "Show or hide Craftwright"
BINDING_NAME_CRAFTWRIGHT_QUICKBUY = "Quick buy (the next vendor flip)"

---------------------------------------------------------------------------------------------------------------------
-- Craftwright's route planner: Hammerprice Crafting's Level.Build, extended so a recipe can make its own materials.
--
-- Level.Build prices a material like Bolt of Silk Cloth at its cheapest source, and crafts it only when one of your
-- characters already knows the recipe; the bolts' own crafts never count toward skill. Here, a recipe whose
-- materials this profession makes can be done two ways at each skill:
--   buy   its materials, as Level.Build does
--   make  them: k crafts of the material's recipe per craft (3 bolts = 3 bolt crafts), bought from their raw
--         materials, and those crafts give skill at their own chance. One craft then gives p(recipe) + k * p(material)
--         points on average, for the main craft's materials plus the raw materials of the made ones.
-- A material recipe you don't know yet can be used once your skill reaches where it's learned (with "learn" on).
-- At each skill the plan takes the recipe and way whose point costs least, by Level.Build's rule: cost / points,
-- or, for a craft that makes money, how much it makes. Owned materials are priced by Core.lua's WithPrices.

-- A recipe item on the auction house: the lowest price the newest look (our search, Marketwright's or Hammerprice's
-- scan) saw it listed at, in the last day, or nil. A recipe isn't bought from a day-old average: it's listed or not.
local RECIPE_FRESH = 24 * 3600
function CW.RecipeOnAH(id)
  -- searched: the cheapest listing that isn't yours, since you buy one. A material's price is the average of the
  -- cheapest 20 (CW.LiveUnit), which for a recipe at 50g, 75g and 75g said 66.7g
  local b = S.books[id]
  if b and CW.Now() - b.t < BOOK_FRESH then
    for _, l in ipairs(b.list) do if not l.own then return l.price end end
    return nil
  end
  local p, kind = CW.LiveUnit(id)
  if p and (kind == "live" or kind == "recent") then return p end
  if kind ~= "old" then return nil end   -- gone, or never seen
  -- seen listed in the last day, and nothing since says it's gone
  local now = CW.Now()
  local rec = CW.HPRecord(id)
  local low, listed, at = CW.MarketwrightItem(id)
  if at and at >= math.max(rec and rec.s or 0, rec and rec.t or 0) then
    if low and (listed or 0) > 0 and now - at < RECIPE_FRESH then return low end
    return nil
  end
  if rec and rec.b and (rec.q or 0) > 0 and rec.t and now - rec.t < RECIPE_FRESH then return rec.b end
  return nil
end

-- Trainers: Hammerprice keeps every recipe a trainer has listed (its skill and fee), for all of them you've visited.
-- The highest skill those lists reach, by profession: below it, a recipe none of them listed isn't a trainer's (it
-- comes from a quest, a drop or someone else); above it, a higher trainer's.
local trainerTop = { n = -1 }
local function TrainerTop(skill)
  local db = HP.db and HP.db.trainers or {}
  local n = 0
  for _ in pairs(db) do n = n + 1 end
  if n ~= trainerTop.n then
    trainerTop = { n = n, top = {}, fees = {} }
    for spell, t in pairs(db) do
      local r = CW.K.Known.Recipe(spell)
      if r and r.skill and t.rank and not CW.SPECIAL_TRAINERS[spell] then
        trainerTop.top[r.skill] = math.max(trainerTop.top[r.skill] or 0, t.rank)
        local f = trainerTop.fees[r.skill] or {}
        trainerTop.fees[r.skill] = f
        if t.cost then f[#f + 1] = { t.rank, t.cost } end
      end
    end
  end
  return trainerTop.top[skill], trainerTop.fees[skill] or {}
end

-- Recipes only certain NPCs teach, not the profession trainers: { [spell] = { Horde = { npc, ... }, Alliance = ... } }.
-- Forever's Discolored Healing Potions (Lesser 85, Discolored 135, Greater 175, Superior 230): Apothecary Renferrel
-- at the Sepulcher (npc 1937, as RXP's Forever guides have it); for the Alliance it's the Odd Child in Westfall, whose
-- id isn't known here, so a visit teaches it (below).
CW.SPECIAL_TRAINERS = {
  [1244645] = { Horde = { 1937 } },
  [1244646] = { Horde = { 1937 } },
  [1244647] = { Horde = { 1937 } },
  [1244648] = { Horde = { 1937 } },
}
local function Special(spell)
  local e = CW.SPECIAL_TRAINERS[spell]
  local fac = UnitFactionGroup and UnitFactionGroup("player") or "Horde"
  return e and e[fac]
end
CW.SpecialTrainers = Special

-- What each trainer you've visited lists (account-wide): CraftwrightDB.trainerLists[npc][skill] =
-- { at, top = highest skill on the list, spells = { [spell] = skill } }. Read whenever a trainer's window is open.
local nameMaps = {}
local function NameMap(skill)
  local list = K.Known.Recipes(skill)
  local m = nameMaps[skill]
  if m and m.src == list then return m.map end
  local map = {}
  for _, r in ipairs(list) do
    local n = CW.SpellName(r.spell) or CW.RecipeName(r.spell)
    if n then if map[n] == nil then map[n] = r.spell else map[n] = false end end
  end
  nameMaps[skill] = { src = list, map = map }
  return map
end

function CW.RecordTrainer()
  local npc = S.atTrainer
  if not (S.ctx.trainer and npc and DB and GetNumTrainerServices and GetTrainerServiceInfo) then return end
  if IsTradeskillTrainer and not IsTradeskillTrainer() then return end
  local n = GetNumTrainerServices() or 0
  if n == 0 then return end
  local forever = (select(4, GetBuildInfo()) or 0) < 20000
  local skills = {}
  for _, p in ipairs(CW.Professions()) do skills[#skills + 1] = p.skill end
  local found = {}
  for i = 1, n do
    local name, a, b = GetTrainerServiceInfo(i)
    local kind = forever and a or b
    if name and kind ~= "header" and kind ~= "subheader" then
      for _, skill in ipairs(skills) do
        local spell = NameMap(skill)[name]
        if spell then
          local rank = GetTrainerServiceSkillReq and select(2, GetTrainerServiceSkillReq(i))
          if not (rank and rank > 0) then rank = K.Level.LearnAt(spell) or 0 end
          local e = found[skill] or { at = CW.Now(), top = 0, spells = {} }
          found[skill] = e
          e.spells[spell] = rank
          e.top = math.max(e.top, rank)
        end
      end
    end
  end
  if not next(found) then return end
  DB.trainerLists = DB.trainerLists or {}
  local rec = DB.trainerLists[npc] or {}
  DB.trainerLists[npc] = rec
  for skill, e in pairs(found) do
    local old = rec[skill]
    local count = 0
    for _ in pairs(e.spells) do count = count + 1 end
    if not old or count >= (old.count or 0) then
      e.count = count
      rec[skill] = e
      if not old then CW.Log("trainer %s lists %d %s recipes (to %d)", tostring(npc), count, skill, e.top) end
    end
  end
end

-- The trainers you've visited that list a recipe: { npc, ... }.
local function ListedBy(spell)
  local out = {}
  for npc, rec in pairs(DB and DB.trainerLists or {}) do
    for _, e in pairs(rec) do
      if e.spells and e.spells[spell] then out[#out + 1] = npc break end
    end
  end
  table.sort(out)
  return out
end
CW.ListedBy = ListedBy

-- The highest skill the trainers you've visited list for a profession, special trainers' recipes left out.
local function RegularTop(skill)
  local top = nil
  for _, rec in pairs(DB and DB.trainerLists or {}) do
    local e = rec[skill]
    if e then
      for spell, rank in pairs(e.spells) do
        if not CW.SPECIAL_TRAINERS[spell] then top = math.max(top or 0, rank) end
      end
    end
  end
  return top
end

-- Whether some trainer teaches a recipe you don't know: one known to (above, or one you've visited listed it), or
-- it's above what the trainers you've visited list (a higher trainer's, then). A recipe in the range they cover that
-- none of them listed comes from somewhere else (a quest, a drop, someone special) until a visit finds who. With no
-- trainer of that profession visited yet, there's no telling: yes.
function CW.TrainerTeaches(spell)
  local K = CW.K
  if Special(spell) then return true end
  if ListedBy(spell)[1] then return true end
  if K.Trainer and K.Trainer.Get and K.Trainer.Get(spell) then return true end
  local r = K.Known.Recipe(spell)
  if not (r and r.skill) then return false end
  local top = RegularTop(r.skill)
  local hpTop = TrainerTop(r.skill)
  if hpTop and (not top or hpTop > top) then top = hpTop end
  if not top then return true end
  return (K.Level.LearnAt(spell) or r.yellow or 0) > top
end

-- A trainer's fee for a recipe: the one recorded at a trainer, else at least the dearest recorded for that profession
-- at or below its skill (fees only rise with skill). Returns fee, whether it's that estimate.
function CW.TrainerFee(spell)
  local K = CW.K
  local fee = K.Trainer and K.Trainer.Cost and K.Trainer.Cost(spell)
  if fee then return fee, false end
  local r = K.Known.Recipe(spell)
  local at = K.Level.LearnAt(spell) or (r and r.yellow) or 0
  local _, fees = TrainerTop(r and r.skill)
  local best = 0
  for _, f in ipairs(fees) do if f[1] <= at and f[2] > best then best = f[2] end end
  return best, true
end

-- How to learn a recipe you don't know, and what it costs: { cost, src } (src: kind "trainer" with its fee, "item"
-- with where it's cheapest, a vendor or the auction house, or held already, "auto"), or nil when it can't be got here.
function CW.LearnInfo(spell, src)
  local K = CW.K
  local Plan = K.Plan
  src = src or K.Level.Source(spell)
  if not src then return nil end
  if src.kind == "auto" then return { cost = 0, src = src } end
  if src.kind ~= "item" then
    if not CW.TrainerTeaches(spell) then return nil end
    local fee, guess = CW.TrainerFee(spell)
    return { cost = fee, src = { kind = "trainer", price = fee, estimate = guess or nil } }
  end
  local items = src.items or { src.item }
  for _, id in ipairs(items) do
    local bags, bank, mail = CW.Held(id)
    if bags + bank + mail > 0 then return { cost = 0, src = { kind = "item", items = items, item = id, from = src.from, held = true } } end
  end
  local best
  for _, id in ipairs(items) do
    local vp = Plan.Vendor(id)
    if vp and not CW.OnlyUnfriendlyVendors(id) and not (best and best.price <= vp) then
      best = { kind = "item", items = items, item = id, price = vp, from = "vendor" }
    end
    local ap = CW.RecipeOnAH(id)
    if ap and not (best and best.price <= ap) then
      best = { kind = "item", items = items, item = id, price = ap, from = "auction" }
    end
  end
  if best then return { cost = best.price, src = best } end
  for _, id in ipairs(items) do
    local v = CW.NearVendor and CW.NearVendor(id)
    if v then
      local est = (CW.SellPrice(id) or 0) * 4
      return { cost = est, src = { kind = "item", items = items, item = id, from = "vendor", price = est, estimate = true } }
    end
  end
  return nil
end

local STICKY = 0.05
local COMMIT = 0.25   -- the step you've started (bought for, taken out for, crafted): kept unless another is a quarter cheaper
local CUT = 0.05

function CW.Build(skill, from, to, opts)
  local K, HP = CW.K, CW.HP
  local Known, Level, Plan = K.Known, K.Level, K.Plan
  opts = opts or {}
  local known = opts.known or {}
  local auto = HP.RecipeAuto or {}
  local learned = {}
  local recipes = Known.Recipes(skill)

  local function has(spell) return known[spell] or learned[spell] or auto[spell] end
  local function learnAt(spell) return Level.LearnAt(spell) end
  -- Recipes on a cooldown (transmutes, Mooncloth): once a day or so, never a way to level.
  local cooldown = {}
  for _, c in pairs(HP.Cooldowns or {}) do
    for sp in pairs(c.spells or {}) do cooldown[sp] = true end
  end

  -- Where a recipe you don't know is learned, and what that costs: { cost, src }. Only ways you can actually take:
  -- a recipe item you hold (bags, bank, mailbox) is free; else the cheaper of a vendor that sells to you (the price
  -- Hammerprice knows) and the auction house when it has one listed now; else a vendor on your continent that Questie
  -- knows sells it (about 4 times what a vendor pays for it). A trainer's recipe when a trainer teaches it
  -- (CW.TrainerTeaches), at its fee. nil when none of that is so: the route can't count on it.
  local sources = {}
  local function source(spell)
    if sources[spell] == nil then sources[spell] = Level.Source(spell) or false end
    return sources[spell] or nil
  end
  local learnable = {}
  local function learnInfo(spell)
    local e = learnable[spell]
    if e ~= nil then return e or nil end
    e = CW.LearnInfo(spell, source(spell)) or false
    if not e and CW.traceBuild then CW.Log("plan: can't learn %s here", CW.RecipeName(spell)) end
    learnable[spell] = e
    return e or nil
  end

  local function usable(spell, s)
    if cooldown[spell] then return false end
    if has(spell) then return true end
    if not opts.learn then return false end
    local at = learnAt(spell)
    return at ~= nil and s >= at and learnInfo(spell) ~= nil
  end

  -- What this profession makes, by item: the recipe for it (one you know first, else the one learned soonest).
  local madeBy = {}
  for _, r in ipairs(recipes) do
    if r.item then
      local cur = madeBy[r.item]
      local better = not cur
        or (has(r.spell) and not has(cur.spell))
        or ((not has(r.spell)) == (not has(cur.spell)) and (learnAt(r.spell) or 999) < (learnAt(cur.spell) or 999))
      if better then madeBy[r.item] = r end
    end
  end

  local priceMemo, kindMemo = {}, {}
  local function market(id)
    local m = priceMemo[id]
    if m == nil then
      local p, kind = Plan.Source(id)
      m = p or false
      priceMemo[id], kindMemo[id] = m, kind
    end
    return m or nil
  end
  -- What the auction house has of a material: the listings our last search saw (each at its own price), else how
  -- many the latest scan saw. The route can't buy past that, so once they're used up it turns to the next cheapest
  -- way. Vendors and crafting have no limit. nil: no limit known.
  local supplyMemo = {}
  local function supply(id)
    local e = supplyMemo[id]
    if e == nil then
      e = false
      market(id)
      if kindMemo[id] == "auction" then
        local b = S.books[id]
        if b and CW.Now() - b.t < BOOK_FRESH and b.total > 0 then
          e = { cap = b.total, ladder = b.list }
        else
          local m = CW.Market(id)
          if m and (m.listed or 0) > 0 then e = { cap = m.listed } end
        end
      end
      supplyMemo[id] = e
    end
    return e or nil
  end
  -- Buying n more of a material after `from` bought already: what it costs, or nil when the auction house hasn't
  -- that many.
  local function buy(id, from, n)
    local m = market(id)
    if not m then return nil end
    local sp = supply(id)
    if not sp then return m * n end
    if from + n > sp.cap + 1e-6 then return nil end
    if not sp.ladder then return m * n end
    local cost, pos, to = 0, 0, from + n
    for _, l in ipairs(sp.ladder) do
      local a, b = math.max(pos, from), math.min(pos + l.qty, to)
      if b > a then cost = cost + (b - a) * l.price end
      pos = pos + l.qty
      if pos >= to then break end
    end
    return cost
  end
  -- What you hold is used first: what you had anyway at what a vendor would pay for it (all that using it gives up),
  -- so owning materials steers the route to them; then what Craftwright bought for the route (opts.paid), at what
  -- selling it back would bring (the AH price less its cut, at the share AH sales count for: ahTrust), so the route
  -- keeps using what it had you buy unless another way is clearly cheaper, without a later step it bought ahead for
  -- jumping the queue; then what buying more costs.
  local free, paid, used = {}, {}, {}
  for id, n in pairs(opts.owned or {}) do free[id] = n end
  for id, n in pairs(opts.paid or {}) do paid[id] = n end
  local function price(id, amount)
    local u, f0, p0 = used[id] or 0, free[id] or 0, paid[id] or 0
    local own = math.max(1, CW.SellPrice(id) or 0)
    local f = math.max(0, f0 - u)
    if f >= amount then return own end
    local cost, rest = f * own, amount - f
    local pLeft = math.max(0, f0 + p0 - math.max(u, f0))
    if pLeft > 0 then
      local take = math.min(pLeft, rest)
      local back = math.max(own, (market(id) or own) * 0.95 * (DB.ahTrust or 1))
      cost, rest = cost + take * back, rest - take
    end
    if rest <= 0 then return cost / amount end
    local c = buy(id, math.max(0, u - f0 - p0), rest)
    if not c then return nil end
    return (cost + c) / amount
  end

  -- What the plan credits for the next craft's output (CW.SaleTerms): the AH price while the route has made fewer
  -- than can sell there (a day's sales, no more than are listed), then the vendor price. Kept for /cw log and the tests.
  CW.buildValues = {}
  local madeNow, terms = {}, {}
  local function value(r)
    if not r.item then return 0 end
    local t = terms[r.item]
    if not t then t = { CW.SaleTerms(r.item) } terms[r.item] = t end
    local low, vendor, can, how = t[1], t[2] or 0, t[3] or 0, t[4]
    local makes = r.makes or 1
    local each = vendor
    -- AH sales are counted at a share of what they'd bring (setting ahTrust): they may not all sell, and the money
    -- comes later than what you spend; a vendor pays now. Below what a vendor pays, the vendor price.
    if low then
      low = low * (DB.ahTrust or 1)
      if low <= vendor then low = nil end
    end
    if how == "keep" then
      each = 0
    elseif low then
      local onAH = math.max(0, math.min(makes, can - (madeNow[r.item] or 0)))
      each = (onAH * low + (makes - onAH) * vendor) / makes
    end
    local v = math.floor(each * makes + 0.5)
    CW.buildValues[r.item] = v
    return v
  end

  local function learnCost(spell)
    if has(spell) then return 0, nil end
    local e = learnInfo(spell)
    if not e then return 0, source(spell) end
    return e.cost, e.src
  end

  -- One way of doing a recipe at skill s: { cost (one craft), missing, points (one craft), make = { [item] = { spell,
  -- per } }, learns }. Owned stock is checked against what a whole point takes (1 / points crafts), not one craft.
  local function way(r, s, makeOn)
    local p = Level.Chance(r.spell, s)
    if p <= 0 then return nil end
    local points = p
    local make, learns = nil, nil
    for i = 1, #r.reagents, 2 do
      local id, qty = r.reagents[i], r.reagents[i + 1]
      local ir = makeOn and madeBy[id]
      if ir and ir.spell ~= r.spell and usable(ir.spell, s) then
        local per = qty / math.max(1, ir.makes or 1)
        points = points + per * Level.Chance(ir.spell, s)
        make = make or {}
        make[id] = { spell = ir.spell, per = per }
        if not has(ir.spell) then
          learns = learns or {}
          learns[#learns + 1] = ir.spell
        end
      end
    end
    if makeOn and not make then return nil end   -- the same as buying
    local perPoint = 1 / points
    local cost, missing = 0, 0
    for i = 1, #r.reagents, 2 do
      local id, qty = r.reagents[i], r.reagents[i + 1]
      local mk = make and make[id]
      local ir = mk and madeBy[id]
      if ir then
        for j = 1, #ir.reagents, 2 do
          local n = ir.reagents[j + 1] * mk.per
          local pr = price(ir.reagents[j], n * perPoint)
          if pr then cost = cost + pr * n else missing = missing + 1 end
        end
      else
        local pr = price(id, qty * perPoint)
        if pr then cost = cost + pr * qty else missing = missing + 1 end
      end
    end
    local back = value(r)
    return { cost = cost - back, mats = cost, back = back, missing = missing, points = points, make = make, learns = learns }
  end

  local out = { steps = {}, cost = 0, crafts = 0, unpriced = 0, unpricedSteps = 0 }
  local step
  local s = from
  while s < to do
    if opts.progress then opts.progress.s = s end
    if opts.yield and (s - from) % 3 == 2 then coroutine.yield() end
    local best, bestScore, bestW, keep, keepScore, keepW
    local fb, fbW
    for _, r in ipairs(recipes) do
      -- a skipped recipe isn't a step, but it still makes materials for the others
      if usable(r.spell, s) and not (opts.skip and opts.skip[r.spell]) then
        for _, makeOn in ipairs(opts.make and { false, true } or { false }) do
          local w = way(r, s, makeOn)
          if w then
            local lc = learnCost(r.spell)
            for _, sp in ipairs(w.learns or {}) do lc = lc + (learnCost(sp)) end
            if w.missing > 0 then
              if not fb or w.points > fbW.points or (w.points == fbW.points and w.missing < fbW.missing) then fb, fbW = r, w end
            else
              local green = math.floor((r.yellow + r.grey) / 2)
              local span = math.max(1, math.min(to, green) - s)
              local score = (w.cost >= 0 and w.cost / w.points or w.cost) + lc / span
              -- your time, when you've said what it's worth (settings): its crafting time at that rate
              if (DB.timeRate or 0) > 0 and CW.Time then score = score + CW.Time.WayCost(r, w, DB.timeRate) end
              if CW.traceBuild then
                CW.Log("plan %d: %s%s cost %d points %.2f learn %d score %d", s, CW.RecipeName(r.spell),
                  makeOn and " (makes)" or "", w.cost, w.points, lc, score)
              end
              if not best or score < bestScore or (score == bestScore and w.points > bestW.points) then
                best, bestScore, bestW = r, score, w
              end
              if step and step.spell == r.spell and (step.make ~= nil) == makeOn then keep, keepScore, keepW = r, score, w end
              if not step and opts.stick and opts.stick.spell == r.spell and (opts.stick.make or false) == makeOn then
                keep, keepScore, keepW = r, score, w
              end
            end
          end
        end
      end
    end
    local picked, w
    if best then
      if keep and keepScore <= bestScore + math.abs(bestScore) * (step and STICKY or COMMIT) then best, bestW = keep, keepW end
      picked, w = best, bestW
    elseif fb then
      picked, w = fb, fbW
    else
      out.stuck = true
      break
    end
    local key = picked.spell .. (w.make and "+make" or "")
    if not step or step.key ~= key then
      step = { key = key, spell = picked.spell, from = s, to = s, crafts = 0, cost = w.missing == 0 and 0 or nil,
               knownCost = w.missing > 0 and 0 or nil, learnCost = 0, make = w.make, unpriced = w.missing > 0 or nil,
               spend = 0, back = 0 }
      if not has(picked.spell) then
        local c, src = learnCost(picked.spell)
        step.learn, step.learnCost = src or { kind = "trainer" }, c
        learned[picked.spell] = true
      end
      for _, sp in ipairs(w.learns or {}) do
        if not has(sp) then
          local c, src = learnCost(sp)
          step.learnMake = step.learnMake or {}
          step.learnMake[#step.learnMake + 1] = { spell = sp, src = src or { kind = "trainer" } }
          step.learnCost = step.learnCost + c
          learned[sp] = true
        end
      end
      out.steps[#out.steps + 1] = step
    end
    -- this point's crafts use up what you hold first
    local crafts = 1 / w.points
    for i = 1, #picked.reagents, 2 do
      local id, qty = picked.reagents[i], picked.reagents[i + 1]
      local mk = w.make and w.make[id]
      local ir = mk and Known.Recipe(mk.spell)
      if ir then
        for j = 1, #ir.reagents, 2 do
          local rid = ir.reagents[j]
          used[rid] = (used[rid] or 0) + ir.reagents[j + 1] * mk.per * crafts
        end
      else
        used[id] = (used[id] or 0) + qty * crafts
      end
    end
    if picked.item then madeNow[picked.item] = (madeNow[picked.item] or 0) + (picked.makes or 1) / w.points end
    step.to = s + 1
    step.crafts = step.crafts + 1 / w.points
    -- crafts for a point when each has chance p of one: on average 1/p, spread (1-p)/p^2
    local p = math.min(1, w.points)
    if p < 1 then step.var = (step.var or 0) + (1 - p) / (p * p) end
    step.spend = step.spend + w.mats / w.points
    step.back = step.back + w.back / w.points
    if step.cost then step.cost = step.cost + w.cost / w.points else step.knownCost = step.knownCost + w.cost / w.points end
    s = s + 1
  end
  out.reached = s
  for _, st in ipairs(out.steps) do
    local n = math.ceil(st.crafts - 1e-9)
    st.subCrafts = 0
    for _, m in pairs(st.make or {}) do st.subCrafts = st.subCrafts + math.ceil(m.per * n - 1e-9) end
    out.cost = out.cost + (st.cost or st.knownCost or 0) + st.learnCost
    -- the same, apart: materials (what you hold at what a vendor pays for it), recipes, and what the crafts bring back
    out.spend = (out.spend or 0) + (st.spend or 0)
    out.learn = (out.learn or 0) + st.learnCost
    out.back = (out.back or 0) + (st.back or 0)
    out.crafts = out.crafts + n + st.subCrafts
    if st.unpriced then out.unpricedSteps = out.unpricedSteps + 1 end
  end
  return out
end

-- Every recipe a step has to learn: the step's own, then the ones for the materials it makes.
function CW.StepLearns(st)
  local out = {}
  if st.learn then out[#out + 1] = { spell = st.spell, src = st.learn } end
  for _, l in ipairs(st.learnMake or {}) do out[#out + 1] = l end
  return out
end
