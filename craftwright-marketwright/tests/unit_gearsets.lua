-- Gear-set items marked in the bags: a glow and the set's icon, nothing on the rest; /craft sets turns it off and on
dofile(TEST_ROOT .. "/stubs.lua")
local fails = 0
local function check(c, m) if not c then fails = fails + 1 print("FAIL: " .. m) end end
ITEMS[19019] = { name = "Thunderfury", icon = 1, stack = 1, sell = 1 }
ITEMS[2589] = { name = "Linen Cloth", icon = 1, stack = 20, sell = 1 }
ITEMS[16866] = { name = "Helm of Might", icon = 1, stack = 1, sell = 1 }
-- two sets: Ret (the sword, the helm) and PvP (the helm)
SETS = { [1] = { "Ret", 132347, { 19019, 16866 } }, [2] = { "PvP", 132349, { 16866 } } }
C_EquipmentSet = {
  GetEquipmentSetIDs = function() local t = {} for id in pairs(SETS) do t[#t + 1] = id end table.sort(t) return t end,
  GetEquipmentSetInfo = function(id) local s = SETS[id] if s then return s[1], s[2], id end end,
  GetItemIDs = function(id) local t = {} for i, x in ipairs(SETS[id][3]) do t[i] = x end return t end,
}
-- the bag: slot 1 the sword, 2 linen, 3 the helm
SLOTS = { [1] = 19019, [2] = 2589, [3] = 16866 }
C_Container = C_Container or {}
C_Container.GetContainerItemID = function(bag, slot) return bag == 0 and SLOTS[slot] or nil end
C_Container.GetContainerItemEquipmentSetInfo = function(bag, slot)
  local id = bag == 0 and SLOTS[slot]
  if not id then return false, "" end
  local names = {}
  for _, sid in ipairs(C_EquipmentSet.GetEquipmentSetIDs()) do
    for _, x in ipairs(SETS[sid][3]) do if x == id then names[#names + 1] = SETS[sid][1] end end
  end
  return #names > 0, table.concat(names, ", ")
end
local bags = CreateFrame("Frame", "ContainerFrameCombinedBags", UIParent)
local buttons = {}
for slot = 1, 4 do
  local b = CreateFrame("Button", nil, bags)
  b:SetSize(37, 37)
  b.GetBagID = function() return 0 end
  b.GetID = function() return slot end
  buttons[slot] = b
end
function bags:EnumerateValidItems() local i = 0 return function() i = i + 1 if buttons[i] then return i, buttons[i] end end end
local CW = LoadAddon()
FireEvent("ADDON_LOADED", "Craftwright")
CraftwrightDB.autoTravel = false
FireEvent("PLAYER_LOGIN")
Advance(0.5)
local function glow(i) local m = rawget(buttons[i], "cwSet") return m and m.glow:IsShown() or false end
local function icons(i)
  local m = rawget(buttons[i], "cwSet")
  local n = 0
  for _, t in ipairs(m and m.icons or {}) do if t.tex:IsShown() then n = n + 1 end end
  return n
end
check(glow(1) and icons(1) == 1, "the sword: glow and the Ret icon")
check(not glow(2) and icons(2) == 0, "linen: nothing")
check(glow(3) and icons(3) == 2, "the helm, in two sets: both icons")
check(not glow(4), "an empty slot: nothing")
-- items move: the linen where the sword was
SLOTS = { [1] = 2589, [2] = 19019, [3] = 16866 }
FireEvent("BAG_UPDATE_DELAYED") Advance(0.5)
check(not glow(1) and glow(2), "the marks follow the items")
-- turned off, and on again
SlashCmdList.CRAFTWRIGHT("sets")
check(not glow(2) and not glow(3), "/craft sets: off")
SlashCmdList.CRAFTWRIGHT("sets")
check(glow(2) and glow(3), "/craft sets again: on")
PRINTS = {}
SlashCmdList.CRAFTWRIGHT("sets check")
local said = table.concat(PRINTS, "\n")
check(said:find("2 sets: PvP, Ret. 2 items marked in the open bags.", 1, true), "/craft sets check (got " .. said .. ")")
-- a set changed: the helm out of both
SETS[1][3] = { 19019 } SETS[2][3] = {}
FireEvent("EQUIPMENT_SETS_CHANGED") Advance(0.5)
check(glow(2) and not glow(3), "a set changed: the helm's mark goes")
-- a client that can't say slot by slot: matched by item
C_Container.GetContainerItemEquipmentSetInfo = nil
SETS[2][3] = { 16866 }
FireEvent("EQUIPMENT_SETS_CHANGED") Advance(0.5)
check(glow(2) and glow(3) and not glow(1), "matched by item when the game can't say by slot")
-- at a vendor: a set item's whole slot covered (blue, its set's icon in the middle), clicks still going to the slot
local realCreate = CreateFrame
CreateFrame = function(...)
  local o = realCreate(...)
  o.SetAllPoints = function(self, rel) self.all = rel end
  o.EnableMouse = function(self, v) self.mouse = v end
  local mk = o.CreateTexture
  o.CreateTexture = function(self, ...)
    local t = mk(self, ...)
    t.SetTexture = function(tt, x) tt.tex = x end
    t.SetAllPoints = function(tt, rel) tt.all = rel end
    return t
  end
  return o
end
local function cover(i) local m = rawget(buttons[i], "cwSet") return m and m.cover and m.cover:IsShown() or false end
check(not cover(2) and not cover(3), "away from a vendor: no cover")
FireEvent("MERCHANT_SHOW") Advance(0.5)
check(cover(2) and cover(3) and not cover(1), "at a vendor: the set items covered, the linen not")
local c = rawget(buttons[2], "cwSet").cover
check(c.all == buttons[2] and c.fill.all == c and c.fill:IsShown(), "the cover fills the whole slot")
check(c.mouse == false, "clicks go through to the slot")
check((c.level or 0) > (buttons[2].level or 1), "above the item's picture, count and border")
check(c.icon.tex == 132347 and c.icon:IsShown() and c.icon.w == 22, "the sword's set icon in the middle, 22 of 37 (got " .. tostring(c.icon.tex) .. ", " .. tostring(c.icon.w) .. ")")
SLOTS = { [1] = 19019, [2] = 2589, [3] = 16866 }
FireEvent("BAG_UPDATE_DELAYED") Advance(0.5)
check(cover(1) and not cover(2), "items moved at the vendor: the cover moves with the sword")
SLOTS = { [1] = 2589, [2] = 19019, [3] = 16866 }
FireEvent("BAG_UPDATE_DELAYED") Advance(0.5)
FireEvent("MERCHANT_CLOSED") Advance(0.5)
check(not cover(2) and not cover(3) and glow(2), "the vendor closed: back to the glow and corner icon")
SlashCmdList.CRAFTWRIGHT("sets")
FireEvent("MERCHANT_SHOW") Advance(0.5)
check(not cover(2) and not cover(3), "marks off: no cover at a vendor either")
SlashCmdList.CRAFTWRIGHT("sets")
FireEvent("MERCHANT_CLOSED") Advance(0.5)
CreateFrame = realCreate
-- bags closed: nothing to do
bags:Hide()
FireEvent("BAG_UPDATE_DELAYED") Advance(0.5)
print(fails == 0 and "GEARSETS OK" or ("GEARSETS FAILS " .. fails))
