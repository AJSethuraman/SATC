"""A small stand-in for the game, enough to run All At Once's real Lua (Lua 5.1, through lupa).

Bags, the bank and one guild bank tab hold stacks; a vendor buys them. A right-click is played the way the game
does it: the tooltip shows the item, the mouse button goes down, then up. Timers run when asked (run()).
"""
import os
from lupa.lua51 import LuaRuntime

SRC = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "AllAtOnce", "AllAtOnce.lua")

PRELUDE = r'''
T = 1000
OUT, TIMERS, TABS = {}, {}, {}
ITEMS = {}           -- [id] = { name, quality, sell, stack }
BAGS = {}            -- [bag] = { size, [slot] = { id, n } }
GUILD = { tab = 1 }  -- [slot] = { id, n }
MONEY, SOLD = 0, {}
MOD = { alt = false, ctrl = false, shift = false }
CURSOR = nil

local function frame()
  local f = { scripts = {}, events = {}, shown = true }
  function f:RegisterEvent(e) self.events[e] = true end
  function f:UnregisterEvent(e) self.events[e] = nil end
  function f:SetScript(k, fn) self.scripts[k] = fn end
  function f:GetScript(k) return self.scripts[k] end
  function f:HookScript(k, fn) local old = self.scripts[k] self.scripts[k] = function(...) if old then old(...) end fn(...) end end
  function f:Show() self.shown = true end
  function f:Hide() self.shown = false end
  function f:IsShown() return self.shown end
  function f:IsVisible() return self.shown end
  return setmetatable(f, { __index = function(t, k)
    if type(k) == "string" and k:match("^%u") then return function() return frame() end end
  end })
end
FRAMES = {}
function CreateFrame(kind, name, parent, tmpl)
  local f = frame()
  FRAMES[#FRAMES + 1] = f
  if name then _G[name] = f end
  return f
end
function Fire(e, ...)
  for _, f in ipairs(FRAMES) do
    if f.events[e] and f.scripts.OnEvent then f.scripts.OnEvent(f, e, ...) end
  end
end
UIParent = frame()
GameTooltip = frame()
function GameTooltip:SetBagItem(bag, slot) end
function GameTooltip:SetGuildBankItem(tab, slot) end

function hooksecurefunc(a, b, c)
  local t, name, fn = a, b, c
  if type(a) == "string" then t, name, fn = _G, a, b end
  local old = t[name]
  t[name] = function(...) local r = { old(...) } fn(...) return unpack(r) end
end

function GetTime() return T end
C_Timer = { After = function(d, fn) TIMERS[#TIMERS + 1] = { at = T + d, fn = fn } end }
function print(...) local t = {} for i = 1, select("#", ...) do t[#t + 1] = tostring((select(i, ...))) end OUT[#OUT + 1] = table.concat(t, " ") end
SlashCmdList = {}
NUM_BAG_SLOTS, NUM_TOTAL_EQUIPPED_BAG_SLOTS, NUM_BANKBAGSLOTS = 4, 4, 0
NUM_CHAT_WINDOWS = 10
function GetChatWindowInfo(i) return TABS[i] end
function FCF_OpenNewWindow(name) TABS[#TABS + 1] = name return frame() end
Enum = { BagIndex = { Bank = -1 } }

function IsAltKeyDown() return MOD.alt end
function IsControlKeyDown() return MOD.ctrl end
function IsShiftKeyDown() return MOD.shift end
function GetCursorInfo() return CURSOR and "item" or nil end
function ClearCursor() CURSOR = nil end

C_Item = {
  GetItemInfo = function(id)
    local i = ITEMS[id]
    if not i then return nil end
    return i.name, "link", i.quality or 1, 1, 1, "", "", i.stack or 20, "", 1, i.sell or 0
  end,
  GetItemCount = function(id)
    local n = 0
    for bag = 0, 4 do for slot, s in pairs(BAGS[bag] or {}) do if type(slot) == "number" and s.id == id then n = n + s.n end end end
    return n
  end,
}

AT = { merchant = false, bank = false, guild = false }
local function get(bag, slot) local b = BAGS[bag] return b and b[slot] end
local function put(bag, slot, s) BAGS[bag][slot] = s end
C_Container = {
  GetContainerNumSlots = function(bag) return BAGS[bag] and BAGS[bag].size or 0 end,
  GetContainerItemInfo = function(bag, slot)
    local s = get(bag, slot)
    if s then return { itemID = s.id, stackCount = s.n, isLocked = false } end
  end,
  -- a right-click use: sells at a vendor, deposits at the guild bank, moves between bags and bank at the bank
  UseContainerItem = function(bag, slot)
    local s = get(bag, slot)
    if not s then return end
    if AT.merchant then
      put(bag, slot, nil)
      MONEY = MONEY + (ITEMS[s.id].sell or 0) * s.n
      SOLD[#SOLD + 1] = { id = s.id, n = s.n }
    elseif AT.guild then
      for g = 1, 98 do if not GUILD[g] then GUILD[g] = s put(bag, slot, nil) break end end
    end
  end,
  PickupContainerItem = function(bag, slot)
    if CURSOR then
      if get(bag, slot) then return end
      put(bag, slot, CURSOR) CURSOR = nil
    else
      CURSOR = get(bag, slot)
      put(bag, slot, nil)
    end
  end,
}

-- the guild bank, its tab on screen
function GetCurrentGuildBankTab() return GUILD.tab end
function GetGuildBankItemLink(tab, slot) local s = GUILD[slot] return s and ("item:" .. s.id .. ":0") or nil end
function GetGuildBankItemInfo(tab, slot) local s = GUILD[slot] if s then return 1, s.n, false end end
function AutoStoreGuildBankItem(tab, slot)
  local s = GUILD[slot]
  if not s then return end
  for bag = 0, 4 do
    for i = 1, (BAGS[bag] and BAGS[bag].size or 0) do
      if not BAGS[bag][i] then BAGS[bag][i] = s GUILD[slot] = nil return end
    end
  end
end
function QueryGuildBankTab() end
'''


class Game:
    def __init__(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(PRELUDE)
        self.g = self.lua.globals()

    def load(self, saved=None):
        if saved:
            self.lua.execute("AllAtOnceDB = " + saved)
        with open(SRC, encoding="utf-8") as f:
            code = f.read()
        self.lua.execute(code)
        return self

    def lua_do(self, code):
        return self.lua.execute(code)

    def item(self, id, name, sell=10, quality=1, stack=20):
        self.lua.execute(f'ITEMS[{id}] = {{ name = "{name}", sell = {sell}, quality = {quality}, stack = {stack} }}')

    def bags(self, size=16):
        self.lua.execute(f"for b = 0, 4 do BAGS[b] = {{ size = {size} }} end")

    def bank(self, size=28):
        self.lua.execute(f"BAGS[-1] = {{ size = {size} }}")

    def put(self, bag, slot, id, n):
        self.lua.execute(f"BAGS[{bag}][{slot}] = {{ id = {id}, n = {n} }}")

    def guild_put(self, slot, id, n):
        self.lua.execute(f"GUILD[{slot}] = {{ id = {id}, n = {n} }}")

    def count(self, where, id):
        if where == "guild":
            return self.lua.eval(f"(function() local n = 0 for s = 1, 98 do local x = GUILD[s] if x and x.id == {id} then n = n + x.n end end return n end)()")
        bags = "-1, -1" if where == "bank" else "0, 4"
        return self.lua.eval(f"(function() local n = 0 for b = {bags} do for s, x in pairs(BAGS[b] or {{}}) do if type(s) == 'number' and x.id == {id} then n = n + x.n end end end return n end)()")

    def at(self, where):
        if where == "merchant":
            self.lua.execute("AT.merchant = true") ; self.fire("MERCHANT_SHOW")
        elif where == "bank":
            self.lua.execute("AT.bank = true") ; self.fire("BANKFRAME_OPENED")
        elif where == "guild":
            self.lua.execute("AT.guild = true") ; self.fire("GUILDBANKFRAME_OPENED")

    def fire(self, event, *args):
        self.g.Fire(event, *args)

    def hold(self, key):
        self.lua.execute(f"MOD.{key} = true")

    def release(self):
        self.lua.execute("MOD.alt, MOD.ctrl, MOD.shift = false, false, false")

    def right_click_bag(self, bag, slot):
        """The mouse over a bag slot (its tooltip shows), the right button down, then up."""
        self.lua.execute(f"GameTooltip:SetBagItem({bag}, {slot})")
        self.fire("GLOBAL_MOUSE_DOWN", "RightButton")
        self.fire("GLOBAL_MOUSE_UP", "RightButton")

    def right_click_guild(self, slot):
        self.lua.execute(f"GameTooltip:SetGuildBankItem(1, {slot})")
        self.fire("GLOBAL_MOUSE_DOWN", "RightButton")
        self.fire("GLOBAL_MOUSE_UP", "RightButton")

    def run(self, seconds=10.0):
        """Timers, in time order, for this many seconds of game time."""
        self.lua.execute(f'''
          local stop = T + {seconds}
          while true do
            table.sort(TIMERS, function(a, b) return a.at < b.at end)
            local t = TIMERS[1]
            if not t or t.at > stop then break end
            table.remove(TIMERS, 1)
            T = t.at
            t.fn()
          end
          T = stop
        ''')

    @property
    def out(self):
        return list(self.g.OUT.values())

    @property
    def tabs(self):
        return list(self.g.TABS.values())

    def money(self):
        return self.g.MONEY
