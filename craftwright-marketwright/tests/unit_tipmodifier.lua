-- Alt or Shift pressed over an item tooltip shows it again; over a player or an NPC nothing is touched. The owner, 12
-- Dec 2026: "also the alt tool tip thing is not working?". Marketwright's log had GameTooltip.lua:122
-- (UnitPlayerControlled), SharedTooltipTemplates.lua:167 and GetUnitAuraByAuraInstanceID errors "tainted by
-- 'Marketwright'", all from MW.OnShift calling GameTooltip:RefreshData() on whatever tooltip was up. This runs the
-- game's item post-call path (TooltipDataProcessor), not the old OnTooltipSetItem one.
dofile(TEST_ROOT .. "/stubs.lua")
time = time or os.time
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
C_ChatInfo = C_ChatInfo or {}
C_ChatInfo.RegisterAddonMessagePrefix = function() return true end
C_ChatInfo.SendAddonMessage = function() return 0 end
function IsInGuild() return false end
C_Item.GetItemInfo = function(id)
  local i = ITEMS[id]
  if not i then return nil end
  return i.name, "link", i.q or 1, i.lvl or 1, 1, "", "", i.stack, i.slot or "", i.icon, i.sell, i.class or 0
end
-- the game's tooltip data: types from Enum.TooltipDataType, item post-calls kept to be run as the game runs them
Enum = Enum or {}
Enum.TooltipDataType = { Item = 0, Spell = 1, Unit = 2 }
local postCalls = {}
TooltipDataProcessor = { AddTooltipPostCall = function(kind, fn) postCalls[kind] = postCalls[kind] or {} table.insert(postCalls[kind], fn) end }
for _, f in ipairs({ "Marketwright.lua", "Restore.lua", "Errors.lua", "Kit.lua", "AH.lua", "Inventory.lua", "Sync.lua",
                     "Record.lua", "Demand.lua", "Flips.lua", "History.lua", "Vendor.lua", "Disenchant.lua" }) do
  assert(loadfile(MW_ROOT .. "/" .. f))("Marketwright", {})
end
local MW = Marketwright
FireEvent("ADDON_LOADED", "Marketwright")
MarketwrightDB.autoScan = false
FireEvent("PLAYER_LOGIN")
Advance(0.1)
check(postCalls[0] and #postCalls[0] == 1, "one item post-call hooked")

ITEMS[10940] = { name = "Strange Dust", icon = 1, stack = 20, sell = 0 }
ITEMS[10939] = { name = "Greater Magic Essence", icon = 1, stack = 10, sell = 0 }
ITEMS[10978] = { name = "Small Glimmering Shard", icon = 1, stack = 20, sell = 0 }
ITEMS[6585] = { name = "Green Boots", icon = 1, stack = 1, sell = 300, q = 2, lvl = 18, class = 4, slot = "INVTYPE_FEET" }
local now = MW.I.Now()
Seen(10940, { b = 100, q = 50, v = 100, t = now })
Seen(10939, { b = 800, q = 20, v = 800, t = now })
Seen(10978, { b = 1200, q = 10, v = 1200, t = now })
Seen(6585, { b = 900, q = 2, v = 900, t = now })

-- A stand-in GameTooltip that keeps what it shows the way the game does (infoList[1]: getterName, getterArgs,
-- tooltipData) and runs the item post-calls after each Set, as TooltipDataHandler.lua's InternalProcessInfo does.
local tt = GameTooltip
local lines, refreshed, sets = {}, 0, {}
tt.AddLine = function(self, l) lines[#lines + 1] = tostring(l) end
tt.AddDoubleLine = function(self, l, r) lines[#lines + 1] = tostring(l) .. " | " .. tostring(r) end
tt.IsShown = function() return true end
tt.RefreshData = function() refreshed = refreshed + 1 end
local info
tt.GetPrimaryTooltipInfo = function() return info end
tt.GetItem = function()
  local d = info and info.tooltipData
  if d and d.type == 0 then return ITEMS[d.id].name, "|cff1eff00|Hitem:" .. d.id .. "::::|h[x]|h|r", d.id end
end
local bag = { [0] = { [3] = 6585 } }
local function Process(getter, args, data)
  lines = {}
  info = { getterName = getter, getterArgs = args, tooltipData = data }
  if data.type == 0 then for _, fn in ipairs(postCalls[0]) do fn(tt, data) end end
end
function tt:SetBagItem(b, s)
  sets[#sets + 1] = "SetBagItem " .. tostring(b) .. "," .. tostring(s)
  Process("GetBagItem", { b, s, n = 2 }, { type = 0, id = bag[b][s], hyperlink = "|Hitem:" .. bag[b][s] .. "::::|h[x]|h" })
end
function tt:SetUnit(u)
  sets[#sets + 1] = "SetUnit " .. tostring(u)
  Process("GetUnit", { u, n = 1 }, { type = 2, guid = "Player-1-0001" })
end
function tt:SetHyperlink(link)
  sets[#sets + 1] = "SetHyperlink"
  local id = tonumber(link:match("item:(%d+)"))
  Process("GetHyperlink", { link, n = 1 }, { type = 0, id = id, hyperlink = link })
end
local function plain(s) return (s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
local function shown() return plain(table.concat(lines, "\n")) end

-- 1. a player under the mouse: Alt and Shift touch nothing (the old code called RefreshData here: the taint)
tt:SetUnit("mouseover")
sets, refreshed = {}, 0
for _, k in ipairs({ "LALT", "RALT", "LSHIFT", "RSHIFT" }) do
  ALT = k:find("ALT") and true or false
  SHIFT = k:find("SHIFT") and true or false
  FireEvent("MODIFIER_STATE_CHANGED", k, 1)
  FireEvent("MODIFIER_STATE_CHANGED", k, 0)
end
ALT, SHIFT = false, false
check(refreshed == 0, "a unit tooltip: never RefreshData (got " .. refreshed .. ")")
check(#sets == 0, "a unit tooltip: nothing set again (got " .. table.concat(sets, "; ") .. ")")
-- a spell, and an unknown kind, likewise
info = { getterName = "GetSpellByID", getterArgs = { 1, n = 1 }, tooltipData = { type = 1, id = 1 } }
FireEvent("MODIFIER_STATE_CHANGED", "LALT", 1)
info = { getterName = "GetUnit", getterArgs = { "target", n = 1 } }
FireEvent("MODIFIER_STATE_CHANGED", "LALT", 1)
check(refreshed == 0 and #sets == 0, "a spell, or no data: nothing touched")

-- 2. an item in a bag, Alt pressed while over it: shown again through its own SetBagItem, with the disenchant lines
tt:SetBagItem(0, 3)
check(not shown():find("Disenchant", 1, true), "no Alt: no disenchant lines")
sets = {}
ALT = true
FireEvent("MODIFIER_STATE_CHANGED", "LALT", 1)
check(sets[1] == "SetBagItem 0,3" and #sets == 1, "Alt down: SetBagItem(0, 3) again (got " .. table.concat(sets, "; ") .. ")")
check(shown():find("  Disenchant | Est: ", 1, true), "Alt down: the disenchant lines (got " .. shown() .. ")")
ALT = false
FireEvent("MODIFIER_STATE_CHANGED", "LALT", 0)
check(#sets == 2 and not shown():find("Disenchant", 1, true), "Alt up: shown again without them")
for _, k in ipairs({ "RALT", "LSHIFT", "RSHIFT" }) do
  sets = {}
  FireEvent("MODIFIER_STATE_CHANGED", k, 1)
  check(sets[1] == "SetBagItem 0,3", k .. ": the item shown again")
end
check(refreshed == 0, "an item: never RefreshData either (got " .. refreshed .. ")")
-- Ctrl and the rest: nothing
sets = {}
FireEvent("MODIFIER_STATE_CHANGED", "LCTRL", 1)
check(#sets == 0, "Ctrl: nothing")

-- 3. Alt held before the mouse gets there: the hover itself shows the lines, nothing else needed
ALT = true
sets = {}
tt:SetBagItem(0, 3)
check(shown():find("  Disenchant | Est: ", 1, true) and shown():find("  Best | ", 1, true), "Alt held, then hover: the lines (got " .. shown() .. ")")
ALT = false

-- 4. an item shown from data with no getter (some panels hand the game the data): shown again by its link
info = { tooltipData = { type = 0, id = 6585, hyperlink = "|Hitem:6585::::|h[x]|h" } }
sets = {}
ALT = true
FireEvent("MODIFIER_STATE_CHANGED", "LALT", 1)
ALT = false
check(sets[1] == "SetHyperlink" and shown():find("Disenchant", 1, true), "no getter: SetHyperlink with its link")

-- 5. the tooltip hidden, or the tooltip setting off: nothing
tt:SetBagItem(0, 3)
sets = {}
tt.IsShown = function() return false end
FireEvent("MODIFIER_STATE_CHANGED", "LALT", 1)
tt.IsShown = function() return true end
MarketwrightDB.tooltip = false
FireEvent("MODIFIER_STATE_CHANGED", "LALT", 1)
MarketwrightDB.tooltip = true
check(#sets == 0, "hidden or off: nothing")

-- 6. an error inside the item lines goes to Marketwright's own error log instead of vanishing
local realOf = MW.Disenchant.Of
MW.Disenchant.Of = function() error("boom in the disenchant lines") end
ALT = true
tt:SetBagItem(0, 3)
ALT = false
MW.Disenchant.Of = realOf
local logged
for _, e in ipairs(MarketwrightDB.errors or {}) do if tostring(e.msg):find("boom in the disenchant lines", 1, true) then logged = e end end
check(logged and logged.stack and logged.stack[1] == "caught in the item tooltip", "a tooltip error: kept in /mw errors")

-- 7. an item link opened from chat (ItemRefTooltip). Alt-clicking a link is the game's modified click (SetItemRef in
-- ItemRef.lua: IsModifiedClick() goes to HandleModifiedItemClick), so it never opens with Alt held: Alt can only be
-- pressed once it's open. Its own SetHyperlink (ItemRefTooltipMixin) closes it when handed the link it already shows,
-- and is plain Lua, so from an add-on it would rebuild tainted; the base one (TooltipDataHandlerMixin, a secure
-- delegate) shows it again.
tt.IsShown = function() return false end
local refInfo, refLines, refSets, refOpen, over = nil, {}, {}, true, true
local function RefProcess(link)
  refLines = {}
  local id = tonumber(link:match("item:(%d+)"))
  local kind = id and 0 or 3
  refInfo = { getterName = "GetHyperlink", getterArgs = { link, n = 1 }, tooltipData = { type = kind, id = id, hyperlink = link } }
  if kind == 0 then for _, fn in ipairs(postCalls[0]) do fn(ItemRefTooltip, refInfo.tooltipData) end end
end
ItemRefTooltip = {
  IsShown = function() return refOpen end,
  IsMouseOver = function() return over end,
  Hide = function() refOpen = false end,
  AddLine = function(self, l) refLines[#refLines + 1] = tostring(l) end,
  AddDoubleLine = function(self, l, r) refLines[#refLines + 1] = tostring(l) .. " | " .. tostring(r) end,
  GetPrimaryTooltipInfo = function() return refInfo end,
  GetItem = function() end,
}
function ItemRefTooltip:SetHyperlink(link)
  refSets[#refSets + 1] = "own"
  if refInfo and refInfo.getterArgs[1] == link then self:Hide() return false end
  RefProcess(link)
end
TooltipDataHandlerMixin = { SetHyperlink = function(self, link)
  if self ~= ItemRefTooltip then return self:SetHyperlink(link) end
  refSets[#refSets + 1] = "base"
  RefProcess(link)
end }
local function refShown() return plain(table.concat(refLines, "\n")) end
local boots = "|cff1eff00|Hitem:6585::::|h[Green Boots]|h|r"
ItemRefTooltip:SetHyperlink(boots)
refSets = {}
check(not refShown():find("Disenchant", 1, true), "chat link: no Alt, no disenchant lines")
ALT = true
FireEvent("MODIFIER_STATE_CHANGED", "LALT", 1)
check(refOpen, "chat link, Alt down: still open (got closed)")
check(refSets[1] == "base" and #refSets == 1, "chat link, Alt down: shown again by the base SetHyperlink (got "
  .. table.concat(refSets, "; ") .. ")")
check(refShown():find("  Disenchant | Est: ", 1, true), "chat link, Alt down: the disenchant lines (got " .. refShown() .. ")")
ALT = false
FireEvent("MODIFIER_STATE_CHANGED", "LALT", 0)
check(refOpen and not refShown():find("Disenchant", 1, true), "chat link, Alt up: shown again without them")
-- the mouse elsewhere (Shift to type a capital in chat): left alone
over, refSets = false, {}
SHIFT = true
FireEvent("MODIFIER_STATE_CHANGED", "LSHIFT", 1)
SHIFT = false
check(#refSets == 0, "chat link, mouse elsewhere: nothing")
over = true
-- a client with no base SetHyperlink: its own is never called (it would close it)
local base = TooltipDataHandlerMixin
TooltipDataHandlerMixin = nil
refSets = {}
FireEvent("MODIFIER_STATE_CHANGED", "LALT", 1)
check(refOpen and #refSets == 0, "no base SetHyperlink: left alone, still open")
TooltipDataHandlerMixin = base
-- a link that isn't an item (a quest, a spell): left alone
RefProcess("|Hquest:1:1|h[A Quest]|h")
refSets = {}
FireEvent("MODIFIER_STATE_CHANGED", "LALT", 1)
check(#refSets == 0, "chat link to a quest: nothing")
-- both up: each shown again
RefProcess(boots)
tt.IsShown = function() return true end
tt:SetBagItem(0, 3)
sets, refSets = {}, {}
FireEvent("MODIFIER_STATE_CHANGED", "RALT", 1)
check(#sets == 1 and #refSets == 1 and refOpen, "item tooltip and chat link both up: each shown again")
ItemRefTooltip, TooltipDataHandlerMixin = nil, nil

-- 8. a failure while showing it again is kept in /mw errors too
tt:SetBagItem(0, 3)
local realSet = tt.SetBagItem
tt.SetBagItem = function() error("boom showing it again") end
FireEvent("MODIFIER_STATE_CHANGED", "LALT", 1)
tt.SetBagItem = realSet
logged = nil
for _, e in ipairs(MarketwrightDB.errors or {}) do if tostring(e.msg):find("boom showing it again", 1, true) then logged = e end end
check(logged, "a failure showing it again: kept in /mw errors")

print(fails == 0 and "TIP MODIFIER OK" or ("TIP MODIFIER FAILS " .. fails))
if fails > 0 then error(fails .. " check(s) failed") end
