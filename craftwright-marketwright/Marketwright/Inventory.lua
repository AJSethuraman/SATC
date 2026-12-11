-- What each of your characters holds beyond their bags: the mailbox (read when you open it) and the bank (read when
-- you're at it). Saved across the account, so every character can see the others'.
--
--   Marketwright.Inventory.Has(itemID)     bags, bank, mail of this character
--   Marketwright.Inventory.MailAt()        when this character's mailbox was last read
--   Marketwright.Inventory.Characters()    { [name] = { mail = { [id] = n }, bank = { [id] = n }, mailAt, bankAt } }
--   Marketwright.Inventory.GuildBank()     { [id] = n } in your guild's bank (the tabs you can see), and when read
--   Marketwright.Inventory.Sales(from, to, all, vendor) your auction sales between two days: { { t, name, id, n,
--                                           gross, net, vendor } }, from the auction house's mail (read whenever the
--                                           mailbox is open); vendor: Craftwright's vendor flips too
--   Marketwright.Inventory.NoteVendorSale(id, n, got, name)  a vendor flip sold: n to a vendor for `got`
--   Marketwright.Inventory.NoteVendorSale(..., cost)  with what those cost, when Craftwright knows
--   Marketwright.Inventory.NoteMade(id, n, each)  you made n of an item, its materials costing `each` apiece then
--   Marketwright.Inventory.NoteBuy(id, n, total)  you bought a stack of n at the auction house for `total` (AH.lua)
--   Marketwright.Inventory.SaleCosts(sales)       what each sale cost you: { [sale] = { cost, n (of them costed) } }
--
-- The guild bank is read when you're at it, tab by tab, and shared with guildmates who have Marketwright: whoever was
-- there last, everyone has it.

local MW = Marketwright
local I = MW.I
local Inv = {}
MW.Inventory = Inv

local atBank, atMail = false, false

local function Me() return MW.Me() end

local function Rec()
  local DB = I.DB()
  if not DB then return nil end
  DB.chars = DB.chars or {}
  local r = DB.chars[Me()]
  if not r then r = { mail = {}, bank = {} } DB.chars[Me()] = r end
  return r
end

function Inv.Characters()
  local DB = I.DB()
  return DB and DB.chars or {}
end

-- The bank's containers: its own slots, then its bags.
function Inv.BankBags()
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

function Inv.ReadBank()
  if not (atBank and C_Container) then return end
  local counts = {}
  for _, bag in ipairs(Inv.BankBags()) do
    for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
      local info = C_Container.GetContainerItemInfo(bag, slot)
      if info and info.itemID then counts[info.itemID] = (counts[info.itemID] or 0) + (info.stackCount or 1) end
    end
  end
  local r = Rec()
  if r then r.bank, r.bankAt = counts, I.Now() end
end

-- A sale's mail: when it came (it keeps 30 days), what sold, how many, for how much, after the house's cut. Each once.
local SALE_KEEP = 30 * 86400

-- What you paid for things, kept 30 days for every character of yours in a market (one makes, another sells):
-- { [id] = { { t, n, each, how = "bought" or "made", direct } }, ... } }, oldest first. "bought": a stack as the game
-- confirmed buying it (direct: it comes straight to your bags, no mail), or the auction house's mail for what you won
-- or bought; "made": what Craftwright says the materials of a craft cost when you made it.
local LOTS_MAX = 40
local function Lots()
  local DB = I.DB()
  if not DB then return nil end
  local key = (MW.HomeKey and MW.HomeKey()) or "?"
  DB.lots = DB.lots or {}
  DB.lots[key] = DB.lots[key] or {}
  return DB.lots[key]
end
Inv.Lots = Lots

function Inv.NoteLot(id, n, each, t, how, direct)
  local L = Lots()
  if not (L and id and n and n > 0 and each and each >= 0 and t) then return end
  local list = L[id] or {}
  list[#list + 1] = { t = t, n = n, each = each, how = how, direct = direct or nil }
  table.sort(list, function(a, b) return a.t < b.t end)
  local now = I.Now()
  while list[1] and (#list > LOTS_MAX or now - list[1].t > SALE_KEEP) do table.remove(list, 1) end
  L[id] = list
end
function Inv.NoteMade(id, n, each) Inv.NoteLot(id, n, each, I.Now(), "made") end

-- A stack bought at the auction house, for the total the game confirmed (AH.lua): a lot, marked as seen there, so a
-- mail for the same buy (should the server send one) isn't taken for a second.
function Inv.NoteBuy(id, n, total)
  if not (id and n and n > 0 and total and total >= 0) then return end
  Inv.NoteLot(id, n, total / n, I.Now(), "bought", true)
end

-- A mail for a buy: true when it's one already noted as it went through (the same thing, as many, for the same, to
-- the copper), which it then marks as mailed.
function Inv.MailedBuy(id, n, total)
  local L = Lots()
  for _, lot in ipairs(L and L[id] or {}) do
    if lot.direct and not lot.mailed and lot.n == n and math.abs(lot.each * lot.n - total) <= 1 then
      lot.mailed = true
      return true
    end
  end
  return false
end

-- Each sale against what you paid, oldest first (what was bought or made first is sold first): { [sale] = { cost,
-- n } }, n being how many of the sale's units had a cost (bought or made before it sold, and kept). sales: every one
-- that could have used up a lot, oldest first doesn't matter (they're sorted here); the tables are only read. A sale
-- that carries its own cost (a vendor flip Craftwright paid for) keeps it, and uses up the newest lot before it: a
-- flip is sold straight after it's bought, and what you bought before to resell is left for the resale.
function Inv.SaleCosts(sales)
  local L = Lots() or {}
  local byId = {}
  for _, sale in ipairs(sales or {}) do
    if sale.id and L[sale.id] then
      byId[sale.id] = byId[sale.id] or {}
      table.insert(byId[sale.id], sale)
    end
  end
  local out = {}
  for id, list in pairs(byId) do
    table.sort(list, function(a, b) return (a.t or 0) < (b.t or 0) end)
    local left = {}
    for i, lot in ipairs(L[id]) do left[i] = lot.n end
    local lots = L[id]
    for _, sale in ipairs(list) do
      local need, cost, got = sale.n or 1, 0, 0
      local from, to, step = 1, #lots, 1
      if sale.cost then from, to, step = #lots, 1, -1 end
      for i = from, to, step do
        local lot = lots[i]
        if need <= 0 then break end
        if lot.t <= (sale.t or 0) then
          local take = math.min(need, left[i])
          if take > 0 then
            left[i], need, got, cost = left[i] - take, need - take, got + take, cost + take * lot.each
          end
        elseif step == 1 then
          break
        end
      end
      if got > 0 and not sale.cost then out[sale] = { cost = cost, n = got } end
    end
  end
  return out
end

-- The mailbox at the last look of this visit: how many mails the server has, and how many of each kind were in view.
local mailSeen
local function NoteSales()
  if not (GetInboxNumItems and GetInboxInvoiceInfo and GetInboxHeaderInfo) then return end
  local r = Rec()
  if not r then return end
  r.sales = r.sales or {}
  local now = I.Now()
  -- what's in the mailbox now: each kind of sale (item, price, how many) and how many mails of it. A sale is new when
  -- there are more mails of its kind than at the last look: so two lots alike sold close together count twice, and a
  -- mail left in the mailbox isn't counted again the next day.
  local now_, info = {}, {}
  local boughtNow, bought = {}, {}
  for i = 1, GetInboxNumItems() or 0 do
    local kind, name, _, bid, _, _, cut, _, _, _, count = GetInboxInvoiceInfo(i)
    if kind == "buyer" and name and (bid or 0) > 0 then
      local k = name .. "|" .. bid .. "|" .. (count or 1)
      boughtNow[k] = (boughtNow[k] or 0) + 1
      local daysLeft = select(7, GetInboxHeaderInfo(i))
      local came = now
      if type(daysLeft) == "number" and daysLeft % 1 ~= 0 then came = now - (30 - daysLeft) * 86400 end
      bought[k] = bought[k] or { name = name, bid = bid, count = count or 1, came = {} }
      table.insert(bought[k].came, math.floor(came))
    end
    if kind == "seller" and name and (bid or 0) > 0 then
      local k = name .. "|" .. bid .. "|" .. (count or 1)
      now_[k] = (now_[k] or 0) + 1
      local daysLeft = select(7, GetInboxHeaderInfo(i))
      -- when it came: from the days the mail has left (30 when it comes) when the client says it to the minute;
      -- whole days only, it's just now (it came since the last look)
      local came = now
      if type(daysLeft) == "number" and daysLeft % 1 ~= 0 then came = now - (30 - daysLeft) * 86400 end
      info[k] = info[k] or { name = name, bid = bid, cut = cut or 0, count = count or 1, came = {} }
      table.insert(info[k].came, math.floor(came))
    end
  end
  local first = r.inbox == nil
  r.inbox = r.inbox or {}
  r.inboxBuy = r.inboxBuy or {}
  -- Mails taken or deleted since the last look come off the counts: the server has fewer, and no more went from view
  -- than left the server (a list still loading, or shown afresh, loses mails from view with the server's count as it
  -- was: those stay counted). Until 11 Dec 2026 the counts only went up while the server held more than was shown,
  -- so with 30 sales alike and 25 in view, the 5 that came into view once those were taken were never counted.
  local shown, total = GetInboxNumItems()
  shown = shown or 0
  total = total or shown
  local p = mailSeen
  if p and p.rec == r and not first and total < p.total then
    local fell = 0
    for k, n in pairs(p.sold) do fell = fell + math.max(0, n - (now_[k] or 0)) end
    for k, n in pairs(p.bought) do fell = fell + math.max(0, n - (boughtNow[k] or 0)) end
    if fell <= p.total - total then
      for _, c in ipairs({ { p.sold, now_, r.inbox }, { p.bought, boughtNow, r.inboxBuy } }) do
        for k, n in pairs(c[1]) do
          local d = n - (c[2][k] or 0)
          if d > 0 and c[3][k] then
            local left = c[3][k] - d
            c[3][k] = left > 0 and left or nil
          end
        end
      end
    end
  end
  mailSeen = { rec = r, total = total, sold = now_, bought = boughtNow }
  for k, n in pairs(now_) do
    local had = r.inbox[k] or 0
    if first then
      -- the first look since this version: what older versions already counted from these mails stays as it is
      local counted = 0
      for _, sale in pairs(r.sales) do
        if not sale.vendor and sale.name .. "|" .. sale.gross .. "|" .. sale.n == k then counted = counted + 1 end
      end
      had = math.min(n, counted)
    end
    local e = info[k]
    table.sort(e.came)
    for x = had + 1, n do
      local t = e.came[x] or now
      local id = C_Item and C_Item.GetItemInfoInstant and C_Item.GetItemInfoInstant(e.name)
      local key = k .. "|" .. t .. "|" .. x
      while r.sales[key] do key = key .. "+" end
      r.sales[key] = { t = t, name = e.name, id = id, n = e.count, gross = e.bid, net = e.bid - e.cut }
    end
  end
  -- what you bought: a lot each, the same way (a mail of its kind more than last time is a new one)
  for k, n in pairs(boughtNow) do
    local e = bought[k]
    table.sort(e.came)
    local id = C_Item and C_Item.GetItemInfoInstant and C_Item.GetItemInfoInstant(e.name)
    for x = (r.inboxBuy[k] or 0) + 1, n do
      if id and not Inv.MailedBuy(id, e.count, e.bid) then Inv.NoteLot(id, e.count, e.bid / e.count, e.came[x] or now, "bought") end
    end
  end
  -- the mailbox seen whole: what's in it now; still loading, or more on the server than it shows: what's gone from
  -- view may just not be shown yet, so the counts only go up (but for what was taken, above)
  if total <= shown and not first then
    r.inbox = {}
    r.inboxBuy = {}
    for k, n in pairs(now_) do r.inbox[k] = n end
    for k, n in pairs(boughtNow) do r.inboxBuy[k] = n end
  else
    for k, n in pairs(now_) do if n > (r.inbox[k] or 0) then r.inbox[k] = n end end
    for k, n in pairs(boughtNow) do if n > (r.inboxBuy[k] or 0) then r.inboxBuy[k] = n end end
  end
  for key, sale in pairs(r.sales) do if now - (sale.t or 0) > SALE_KEEP then r.sales[key] = nil end end
end

-- Something sold to a vendor that was bought to sell there (Craftwright's vendor flips): kept with your sales, marked
-- vendor, for what the vendor paid (no cut), and what those cost when Craftwright says (what it paid for them at the
-- auction house). Without a cost, it's matched against the auction house's mail for buying it, like any sale; but
-- what you buy that comes straight to your bags (commodities) sends no mail.
local function StandIn(name, id) return type(name) == "string" and name:lower() == "item " .. tostring(id) end

function Inv.NoteVendorSale(id, n, got, name, cost)
  local r = Rec()
  if not (r and id and n and n > 0 and got) then return end
  r.sales = r.sales or {}
  local t = I.Now()
  local key = "vendor|" .. id .. "|" .. t
  while r.sales[key] do key = key .. "+" end
  -- "Item 4242" is what the caller passes when nothing had the name yet: the game's name, if it has one by now
  if not name or StandIn(name, id) then
    name = (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(id)) or name or ("item " .. id)
  end
  r.sales[key] = { t = t, name = name, id = id, n = n, gross = got, net = got, vendor = true,
                   cost = type(cost) == "number" and cost >= 0 and math.floor(cost + 0.5) or nil }
end

-- Your sales from the auction house's mail, these days: this character's, or (all) every character of yours in this
-- market. vendor: the vendor flips too (Inv.NoteVendorSale); without it, only what sold on the auction house, which
-- is what a share of the market is worked out from.
function Inv.Sales(fromDay, toDay, all, vendor)
  local list = {}
  if all then
    local DB = I.DB()
    local market = MW.HomeKey and MW.HomeKey()
    for _, r in pairs(DB and DB.chars or {}) do
      local theirs = r.market or (r.crafting and r.crafting.market)
      if not theirs or theirs == market then list[#list + 1] = r end
    end
  else
    list[1] = Rec()
  end
  local out = {}
  for _, r in ipairs(list) do
    for _, sale in pairs(r and r.sales or {}) do
      local d = I.DayOf(sale.t or 0)
      if d >= fromDay and d <= toDay and (vendor or not sale.vendor) then
        -- a vendor sale noted before the game knew the item's name: named now, and kept that way
        if sale.vendor and sale.id and StandIn(sale.name, sale.id) then
          local name = C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(sale.id)
          if name and name ~= "" then sale.name = name end
        end
        out[#out + 1] = sale
      end
    end
  end
  table.sort(out, function(a, b) return a.t < b.t end)
  return out
end

function Inv.ReadMail()
  if atMail then pcall(NoteSales) end
  if not (atMail and GetInboxNumItems and GetInboxItem) then return end
  local counts = {}
  for i = 1, GetInboxNumItems() or 0 do
    for a = 1, ATTACHMENTS_MAX_RECEIVE or 16 do
      local _, id, _, count = GetInboxItem(i, a)
      if id then counts[id] = (counts[id] or 0) + (count or 1) end
    end
  end
  local r = Rec()
  if r then r.mail, r.mailAt = counts, I.Now() end
end

function Inv.MailAt()
  local r = Rec()
  return r and r.mailAt
end

-- This character's bags (live), bank (live where the game knows it, else as last read) and mailbox (as last read).
function Inv.Has(id)
  id = tonumber(id) or id
  local bags = C_Item and C_Item.GetItemCount and C_Item.GetItemCount(id, false) or (GetItemCount and GetItemCount(id)) or 0
  local withBank = C_Item and C_Item.GetItemCount and C_Item.GetItemCount(id, true) or (GetItemCount and GetItemCount(id, true)) or bags
  local r = Rec()
  local bank = math.max(withBank - bags, r and r.bank and r.bank[id] or 0)
  local mail = r and r.mail and r.mail[id] or 0
  return bags, bank, mail
end

---------------------------------------------------------------------------------------------------------------------
-- The guild bank

local atGB, gbChanged = false, false
local GB_KIND = "G"

local function GuildKey()
  local guild = GetGuildInfo and GetGuildInfo("player")
  if not guild then return nil end
  return MW.HomeKey() .. "|" .. guild
end

local function GBStore(key)
  local DB = I.DB()
  if not (DB and key) then return nil end
  DB.gbank = DB.gbank or {}
  DB.gbank[key] = DB.gbank[key] or { tabs = {} }
  return DB.gbank[key]
end

-- The tabs the server has sent are read: one with anything in it, or one it has answered for twice since the bank
-- opened and both times with nothing in it (empty, not just unsent).
-- The event that says a tab came doesn't say which. Until 11 Dec 2026 every tab was asked for 0.3 seconds apart and
-- an event was put down to the last one asked, so with answers slower than that a tab not yet in was taken as empty,
-- kept, and sent to the whole guild as empty when the bank was shut early; the tab on screen was taken as empty at
-- the first look, the same way. Now one tab is asked for at a time, the next when that one's event has come, and an
-- empty one is asked for a second time: an event that was no answer (a guildmate moving something) is then followed
-- by the real one before the tab counts as empty.
local gbLoaded, gbAsked, gbWait, gbEmpty = {}, nil, {}, {}   -- gbLoaded[tab]: events since it was asked for
local gbVisit, gbAskN = 0, 0
local GB_NEXT, GB_NO_ANSWER = 0.1, 2   -- seconds: before the next tab is asked for; before one with no answer is passed over

function Inv.ReadGuildBank()
  if not (atGB and GetNumGuildBankTabs and GetGuildBankItemLink and GetGuildBankItemInfo) then return end
  local g = GBStore(GuildKey())
  if not g then return end
  for tab = 1, GetNumGuildBankTabs() or 0 do
    local _, _, viewable = GetGuildBankTabInfo(tab)
    if viewable then
      local counts, any = {}, false
      for slot = 1, (MAX_GUILDBANK_SLOTS_PER_TAB or 98) do
        local link = GetGuildBankItemLink(tab, slot)
        local id = link and tonumber(link:match("item:(%d+)"))
        if id then
          local _, count = GetGuildBankItemInfo(tab, slot)
          counts[id] = (counts[id] or 0) + (count or 1)
          any = true
        end
      end
      gbEmpty[tab] = not any
      if any or (gbLoaded[tab] or 0) >= 2 then
        g.tabs[tab] = { at = I.Now(), items = counts }
        gbChanged = true
      end
    end
  end
end

-- Asks the server for the next tab waiting, when none is being waited on; its answer comes as
-- GUILDBANKBAGSLOTS_CHANGED. One that gets no answer is passed over, so the ones after it are still asked for.
local function AskNext(visit)
  if not atGB or visit ~= gbVisit or gbAsked then return end
  local tab = table.remove(gbWait, 1)
  if not tab then return end
  gbAsked = tab
  gbAskN = gbAskN + 1
  local n = gbAskN
  QueryGuildBankTab(tab)
  C_Timer.After(GB_NO_ANSWER, function()
    if n == gbAskN and gbAsked == tab then gbAsked = nil AskNext(visit) end
  end)
end

-- The bank opened: every tab you can see is asked for, one at a time.
local function QueryTabs()
  gbVisit = gbVisit + 1
  gbLoaded, gbAsked, gbWait, gbEmpty = {}, nil, {}, {}
  if not (GetNumGuildBankTabs and QueryGuildBankTab) then return end
  for tab = 1, GetNumGuildBankTabs() or 0 do
    local _, _, viewable = GetGuildBankTabInfo(tab)
    if viewable then gbWait[#gbWait + 1] = tab end
  end
  local visit = gbVisit
  C_Timer.After(0.3, function() AskNext(visit) end)
end

function Inv.GuildBank()
  local g = GBStore(GuildKey())
  local out, at = {}, nil
  for _, t in pairs(g and g.tabs or {}) do
    for id, n in pairs(t.items or {}) do out[id] = (out[id] or 0) + n end
    at = math.max(at or 0, t.at or 0)
  end
  return out, at
end

-- Shared: "key\n" then a line a tab: "tab,at,id:n id:n ...". Newer tabs replace older ones.
local function GBText()
  local key = GuildKey()
  local g = GBStore(key)
  if not g then return "" end
  local lines = { key }
  for tab, t in pairs(g.tabs) do
    local parts = {}
    for id, n in pairs(t.items or {}) do parts[#parts + 1] = id .. ":" .. n end
    lines[#lines + 1] = tab .. "," .. (t.at or 0) .. "," .. table.concat(parts, " ")
  end
  return table.concat(lines, "\n")
end

local function GBSend()
  if MW.Sync and MW.Sync.Send and MW.Sync.On and MW.Sync.On() and GuildKey() then MW.Sync.Send(GB_KIND, "gbank", GBText) end
end

local function GBGot(sender, text)
  local key, rest = text:match("^([^\n]*)\n?(.*)$")
  if not key or key ~= GuildKey() then return end
  local g = GBStore(key)
  local changed = false
  for line in (rest or ""):gmatch("[^\n]+") do
    local tab, at, list = line:match("^(%d+),(%d+),(.*)$")
    tab, at = tonumber(tab), tonumber(at)
    if tab and at and at <= I.Now() + 300 and (not g.tabs[tab] or (g.tabs[tab].at or 0) < at) then
      local items = {}
      for id, n in (list or ""):gmatch("(%d+):(%d+)") do items[tonumber(id)] = tonumber(n) end
      g.tabs[tab] = { at = at, items = items }
      changed = true
    end
  end
  if changed then I.Log("sync: guild bank from %s", (sender or "?"):gsub("%-.*$", "")) MW.Changed() end
end
Inv.GBText, Inv.GBGot = GBText, GBGot

local ev = CreateFrame("Frame")
local handlers = {
  BANKFRAME_OPENED = function() atBank = true C_Timer.After(0.3, Inv.ReadBank) end,
  BANKFRAME_CLOSED = function() Inv.ReadBank() atBank = false end,
  BAG_UPDATE_DELAYED = function() if atBank then Inv.ReadBank() end end,
  PLAYERBANKSLOTS_CHANGED = function() if atBank then Inv.ReadBank() end end,
  MAIL_SHOW = function() atMail = true mailSeen = nil end,
  MAIL_INBOX_UPDATE = function() Inv.ReadMail() end,
  MAIL_CLOSED = function() Inv.ReadMail() atMail = false end,
  GUILDBANKFRAME_OPENED = function() atGB = true QueryTabs() C_Timer.After(0.5, Inv.ReadGuildBank) end,
  GUILDBANKBAGSLOTS_CHANGED = function()
    if atGB then
      local tab = gbAsked
      if tab then gbAsked = nil gbLoaded[tab] = (gbLoaded[tab] or 0) + 1 end
      Inv.ReadGuildBank()
      if tab then
        -- came back empty: asked for once more before it counts as empty
        if gbEmpty[tab] and gbLoaded[tab] < 2 then table.insert(gbWait, 1, tab) end
        local visit = gbVisit
        C_Timer.After(GB_NEXT, function() AskNext(visit) end)
      end
    end
  end,
  GUILDBANKFRAME_CLOSED = function()
    Inv.ReadGuildBank()
    atGB = false
    if gbChanged then gbChanged = false MW.Changed() GBSend() end
  end,
  -- the newer clients open the guild bank through the interaction manager
  PLAYER_INTERACTION_MANAGER_FRAME_SHOW = function(kind)
    local gb = Enum and Enum.PlayerInteractionType and Enum.PlayerInteractionType.GuildBanker
    if gb and kind == gb and not atGB then atGB = true QueryTabs() C_Timer.After(0.5, Inv.ReadGuildBank) end
  end,
  PLAYER_INTERACTION_MANAGER_FRAME_HIDE = function(kind)
    local gb = Enum and Enum.PlayerInteractionType and Enum.PlayerInteractionType.GuildBanker
    if gb and kind == gb and atGB then
      Inv.ReadGuildBank()
      atGB = false
      if gbChanged then gbChanged = false MW.Changed() GBSend() end
    end
  end,
  PLAYER_LOGIN = function()
    if MW.Sync and MW.Sync.Register then
      MW.Sync.Register(GB_KIND, GBGot)
      if MW.Sync.OnHello then MW.Sync.OnHello(function() C_Timer.After(8, GBSend) end) end
    end
  end,
}
-- an event this client doesn't have is skipped
for e in pairs(handlers) do pcall(ev.RegisterEvent, ev, e) end
ev:SetScript("OnEvent", function(_, e, ...)
  local ok, err = pcall(handlers[e], ...)
  if not ok then I.Log("%s error: %s", e, tostring(err)) if MW.Caught then MW.Caught(err, e) end end
end)
